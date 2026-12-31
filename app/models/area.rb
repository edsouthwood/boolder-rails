class Area < ApplicationRecord
  include PgSearchable
  include KeepsOldSlugs

  init_pg_searchable trigram_threshold: 0.5, trigram_low_threshold: 0.45

  has_many :boulders, dependent: :destroy
  has_many :problems, dependent: :destroy
  has_many :circuits, -> { distinct }, through: :problems
  has_many :poi_routes, dependent: :destroy
  has_many :topos, dependent: :nullify
  has_many :photo_contributions, dependent: :destroy
  belongs_to :cluster, optional: true
  belongs_to :bleau_area, optional: true

  has_one_attached :cover do |attachable|
    attachable.variant :thumb, resize_to_limit: [ 400, 400 ], saver: { quality: 80, strip: true, interlace: true }, preprocessed: true
    attachable.variant :medium, resize_to_limit: [ 800, 800 ], saver: { quality: 80, strip: true, interlace: true }, preprocessed: true
  end

  audited

  scope :published, -> { where(published: true) }
  include HasTagsConcern

  normalizes :name, :short_name, :description_en, :warning_en, with: ->(s) { s.strip.presence }

  validates :tags, array: { inclusion: { in: %w[popular beginner_friendly family_friendly dry_fast sheltered sensitive_access remote] } }
  validates :slug, presence: true
  # Only checked when the slug changes: some older crags have capitals (HolwellTor), and those
  # must stay editable without changing their address
  with_options if: :will_save_change_to_slug?, allow_blank: true do
    validates :slug, format: { with: Cluster::SLUG_FORMAT, message: Cluster::SLUG_FORMAT_MESSAGE }
    validates :slug, exclusion: { in: Cluster::RESERVED_SLUGS, message: "is used by another page" }
    validates :slug, uniqueness: { case_sensitive: false, message: "is already another crag's address" }
  end
  validate :slug_not_used_by_a_group, if: :will_save_change_to_slug?
  after_update :move_admin_access, if: :saved_change_to_slug?

  # Cache key for things built from the area's problems (grade chart, level squares): adding,
  # placing or hiding a problem or boulder doesn't touch the area itself
  def problems_cache_key
    [ self, problems.maximum(:updated_at), boulders.maximum(:updated_at) ]
  end

  def levels
    @levels ||= 1.upto(8).map { |level| [ level, problems.shown.with_location.level(level).count ] }.to_h
  end

  def self.beginner_friendly
    published.any_tags(:beginner_friendly).
    map { |area| [ area, area.problems.shown.with_location.count ] }.sort { |a, b| b.second <=> a.second }.map(&:first).
    sort_by { |a| -a.circuits.select(&:beginner_friendly?).length }
  end

  def self.with_ids_keep_order(ids)
    where(id: ids).sort_by { |a| ids.index(a.id) }
  end

  # The saved slug, so a form re-shown after a rejected new slug still posts to this area
  def to_param
    persisted? ? slug_in_database : slug
  end

  def name_debug
    [ id, name ].join(" - ")
  end

  # Fallback viewport (roughly Dartmoor) used when an area has no located
  # boulders or problems to derive real bounds from.
  DEFAULT_BOUNDS = {
    south_west: { lat: 50.50, lon: -4.10 },
    north_east: { lat: 50.65, lon: -3.75 }
  }.freeze

  # The area closest to a point (an RGeo point, e.g. a contribution's GPS), measured to its
  # nearest located problem or placed boulder outline, or to the pin of the suggested crag
  # it was made from (so a new area is found before anything in it is mapped). Returns
  # [area, metres] or nil when nothing is within `within` metres.
  def self.nearest_to(point, within: 1000)
    return if point.blank?

    geog = sanitize_sql_array([ "ST_GeogFromText(?)", point.as_text ])
    sql = <<~SQL
      SELECT area_id, MIN(d) AS d FROM (
        SELECT area_id, ST_Distance(location, #{geog}) AS d FROM problems
          WHERE location IS NOT NULL AND ST_DWithin(location, #{geog}, #{within.to_f})
        UNION ALL
        SELECT area_id, ST_Distance(polygon, #{geog}) AS d FROM boulders
          WHERE polygon IS NOT NULL AND ST_DWithin(polygon, #{geog}, #{within.to_f})
        UNION ALL
        SELECT area_id, ST_Distance(location, #{geog}) AS d FROM crag_suggestions
          WHERE state = 'accepted' AND area_id IS NOT NULL AND ST_DWithin(location, #{geog}, #{within.to_f})
      ) near GROUP BY area_id ORDER BY d LIMIT 1
    SQL
    row = connection.select_one(sql)
    row && [ find(row["area_id"]), row["d"].to_f ]
  end

  # A slug for a new area that doesn't clash with an existing one ("new-crag", "new-crag-2", …).
  def self.unique_slug_for(name)
    base = name.to_s.tr("_", " ").parameterize.presence || "area"
    pattern = "#{sanitize_sql_like(base.downcase)}%"
    taken = (where("LOWER(slug) LIKE ?", pattern).pluck(:slug) + Cluster.where("slug LIKE ?", pattern).pluck(:slug)).map(&:downcase) + Cluster::RESERVED_SLUGS +
      OldSlug.where("LOWER(slug) LIKE ?", pattern).pluck(:slug).map(&:downcase)
    return base unless taken.include?(base)

    (2..).each { |n| return "#{base}-#{n}" unless taken.include?("#{base}-#{n}") }
  end

  def bounds
    @bounds ||=
      bounds_from(boulders.placed.shown.where(ignore_for_area_hull: false), :polygon) ||
      bounds_from(problems.with_location, :location) ||
      # Approximate boulder positions from a map-points import, before anything is drawn
      bounds_from(boulders.shown.where.not(location: nil), :location) ||
      { south_west: nil, north_east: nil }
  end

  # Metres from point to the nearest thing already mapped here (an outline, a pin, a located
  # problem), leaving out one boulder and its problems; nil when nothing else is mapped
  def metres_to_nearest_mapped(point, except_boulder: nil)
    sql = Area.sanitize_sql([ <<~SQL, point: point.as_text, area: id, boulder: except_boulder&.id ])
      WITH pt AS (SELECT ST_GeomFromText(:point, 4326)::geography AS g)
      SELECT LEAST(
        (SELECT MIN(ST_Distance(polygon, pt.g)) FROM boulders, pt WHERE area_id = :area AND polygon IS NOT NULL),
        (SELECT MIN(ST_Distance(location, pt.g)) FROM boulders, pt
          WHERE area_id = :area AND location IS NOT NULL AND id IS DISTINCT FROM :boulder),
        (SELECT MIN(ST_Distance(location, pt.g)) FROM problems, pt
          WHERE area_id = :area AND location IS NOT NULL AND boulder_id IS DISTINCT FROM :boulder))
    SQL
    Area.connection.select_value(sql)&.to_f
  end

  # Six-figure OS grid reference for the middle of the area's bounds, or nil before anything
  # is placed.
  def grid_reference
    sw, ne = bounds.values_at(:south_west, :north_east)
    return nil unless sw && ne

    GridReference.from_point(FACTORY.point((sw.lon + ne.lon) / 2, (sw.lat + ne.lat) / 2))
  end

  def serialized_bounds
    sw = bounds[:south_west]
    ne = bounds[:north_east]
    {
      south_west: { lat: sw&.lat || DEFAULT_BOUNDS[:south_west][:lat], lng: sw&.lon || DEFAULT_BOUNDS[:south_west][:lon] },
      north_east: { lat: ne&.lat || DEFAULT_BOUNDS[:north_east][:lat], lng: ne&.lon || DEFAULT_BOUNDS[:north_east][:lon] }
    }
  end

  # TODO: rewrite in SQL
  def main_circuits
    circuits.select { |c| c.problems.where(area_id: id).count >= 10 }.sort_by(&:average_grade)
  end

  def sorted_circuits
    circuits.sort_by(&:average_grade)
  end

  # Other published crags in the same group, by name
  def group_siblings
    return [] unless cluster

    cluster.published_areas.reject { |a| a.id == id }
  end

  def nearby_areas(limit: 3, except: [])
    sw = bounds[:south_west]
    ne = bounds[:north_east]
    return [] unless sw && ne

    center_lon = (sw.lon + ne.lon) / 2.0
    center_lat = (sw.lat + ne.lat) / 2.0

    Area.published
      .where.not(id: [ id, *except.map(&:id) ])
      .joins(:boulders)
      .merge(Boulder.placed)
      .group("areas.id")
      .order(Arel.sql("ST_Distance(ST_Centroid(ST_Collect(boulders.polygon::geometry)), ST_SetSRID(ST_MakePoint(#{center_lon}, #{center_lat}), 4326))"))
      .limit(limit)
  end

  # A short fingerprint of everything "Save for offline" stores for an area (problems,
  # boulders, parking, topo lines and photos, cover): it changes whenever any of them do, so a
  # device can tell its saved copy is out of date. Batched so a page listing every area
  # costs a handful of queries. Returns { area_id => "1a2b3c4d5e6f" }.
  def self.offline_versions(areas)
    ids = areas.map(&:id)
    by_area = "problems.area_id"
    latest = OFFLINE_VERSION_LATEST
    parts = [
      Problem.where(area_id: ids).group(by_area).pluck(by_area, latest[:problems]),
      Boulder.where(area_id: ids).group(:area_id).pluck(:area_id, latest[:boulders]),
      PoiRoute.joins(:poi).where(area_id: ids).group("poi_routes.area_id").pluck("poi_routes.area_id", latest[:parking]),
      Line.reorder(nil).joins(:problem).where(problems: { area_id: ids }).group(by_area).pluck(by_area, latest[:lines]),
      Topo.published.joins(lines: :problem).where(problems: { area_id: ids }).group(by_area)
        .pluck(by_area, latest[:topos], Arel.sql("array_agg(DISTINCT topos.id ORDER BY topos.id)")),
      ActiveStorage::Attachment.where(name: "photo", record_type: "Topo")
        .joins("JOIN lines ON lines.topo_id = active_storage_attachments.record_id")
        .joins("JOIN problems ON problems.id = lines.problem_id")
        .where(problems: { area_id: ids }).group(by_area)
        .pluck(by_area, Arel.sql("array_agg(DISTINCT active_storage_attachments.blob_id ORDER BY active_storage_attachments.blob_id)")),
      ActiveStorage::Attachment.where(name: "cover", record_type: "Area", record_id: ids).pluck(:record_id, :blob_id)
    ].map { |rows| rows.to_h { |area_id, *values| [ area_id, values ] } }

    areas.to_h do |area|
      fingerprint = [ OFFLINE_FORMAT, area.updated_at.to_f, *parts.map { |part| part[area.id] } ].to_json
      [ area.id, Digest::SHA256.hexdigest(fingerprint)[0, 12] ]
    end
  end

  # Bump when what a saved area contains changes shape (e.g. new fields in the map data
  # that offline features rely on): every saved copy then shows "Update available".
  # 2: map-data problems carry areaName, area-labels carry path (offline search).
  # 3: problem pages link "Report a mistake"; the report form is saved too.
  # 5: the area's boulders page is saved too.
  # 6: map-data carries parking points.
  # 7: map-data carries suggested approach lines.
  # 8: map-data problems carry their boulder's page (the popup for overlapping dots).
  OFFLINE_FORMAT = 8

  # Literal (non-interpolated) "latest change + row count" expressions per table.
  OFFLINE_VERSION_LATEST = {
    problems: Arel.sql("max(problems.updated_at), count(*)"),
    boulders: Arel.sql("max(boulders.updated_at), count(*)"),
    lines: Arel.sql("max(lines.updated_at), count(*)"),
    topos: Arel.sql("max(topos.updated_at), count(*)"),
    parking: Arel.sql("max(poi_routes.updated_at), max(pois.updated_at), count(*)")
  }.freeze

  def offline_version
    Area.offline_versions([ self ])[id]
  end

  def download_size
    topos_count.to_f * 0.15
  end

  def topos_count
    Topo.published.joins(lines: :problem).where(problems: { area_id: id }).uniq.count
  end

  private

  # Area admins' access is stored by slug, so it has to follow a rename. Unvalidated: an
  # unrelated problem with an account mustn't stop the rename or leave its access behind.
  def move_admin_access
    AdminAccount.where("? = ANY(area_slugs)", slug_before_last_save).find_each do |account|
      account.area_slugs = account.area_slugs - [ slug_before_last_save ] + [ slug ]
      account.save!(validate: false)
    end
  end

  def slug_not_used_by_a_group
    errors.add(:slug, "is already a crag group's address") if slug.present? && Cluster.where(slug: slug.downcase).exists?
  end

  # Pre-built, fully-literal extent expressions keyed by column. Kept as literals
  # (no interpolation) so the column name can never carry untrusted input into SQL.
  BOUNDS_EXTENT_EXPRESSIONS = {
    polygon: [
      Arel.sql("ST_XMin(ST_Extent(polygon::geometry))"),
      Arel.sql("ST_YMin(ST_Extent(polygon::geometry))"),
      Arel.sql("ST_XMax(ST_Extent(polygon::geometry))"),
      Arel.sql("ST_YMax(ST_Extent(polygon::geometry))")
    ],
    location: [
      Arel.sql("ST_XMin(ST_Extent(location::geometry))"),
      Arel.sql("ST_YMin(ST_Extent(location::geometry))"),
      Arel.sql("ST_XMax(ST_Extent(location::geometry))"),
      Arel.sql("ST_YMax(ST_Extent(location::geometry))")
    ]
  }.freeze

  # Derives a bounding box from `relation` using the geometry/geography column
  # `column` (:polygon or :location) in a single query. Returns nil when the
  # relation is empty so callers can fall through to the next source.
  def bounds_from(relation, column)
    min_lon, min_lat, max_lon, max_lat = relation.pick(*BOUNDS_EXTENT_EXPRESSIONS.fetch(column))
    return nil if min_lon.nil?

    {
      south_west: FACTORY.point(min_lon, min_lat),
      north_east: FACTORY.point(max_lon, max_lat)
    }
  end
end
