class Boulder < ApplicationRecord
  include SpreadsEstimates

  belongs_to :area
  # Problems on this boulder: set by a problem-list import, by hand, or filled in when a
  # located problem sits on the outline. Independent of location, so unlocated problems count.
  has_many :problems, dependent: :nullify

  normalizes :name, with: ->(s) { s.squish.presence }
  validates :polygon, :location, in_great_britain: true
  validates :name, uniqueness: { scope: :area_id, case_sensitive: false }, allow_nil: true

  # A boulder can exist before it's drawn (a name from a problem list); only placed ones
  # have an outline to draw, match or measure.
  scope :placed, -> { where.not(polygon: nil) }
  scope :unplaced, -> { where(polygon: nil) }
  # Hidden boulders (set aside, e.g. out of scope) and their problems stay off the public site
  scope :shown, -> { where(hidden: false) }

  audited associated_with: :import
  attr_accessor :import # used by audited associated_with: :import
  include CheckConflicts

  # Same tolerance the original geo:compute task used: problems sitting on (or a hair
  # outside) the outline count as being on the boulder.
  TOLERANCE = BigDecimal("1e-06")

  # How far from an outline a photo can be taken and still be matched to that boulder
  MATCH_METRES = 15

  # The placed boulder nearest a photo's GPS position, within MATCH_METRES; nil without GPS.
  def self.nearest_to(lat, lon, within: MATCH_METRES)
    return if lat.nil? || lon.nil?

    point = sanitize_sql_array([ "ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography", lon.to_f, lat.to_f ])
    placed.
      where("ST_DWithin(boulders.polygon, #{point}, ?)", within).
      order(Arel.sql("ST_Distance(boulders.polygon, #{point})")).
      first
  end

  scope :containing, ->(point) {
    where("ST_DWithin(boulders.polygon::geometry, ST_GeomFromText(?, 4326), ?)", point.as_text, TOLERANCE)
  }

  # A placeholder is a small stand-in outline made at a map pin. It stops being one once its
  # outline is reshaped; dragging it whole to the right spot keeps it a placeholder.
  before_save :clear_placeholder_when_reshaped, if: -> { placeholder? && polygon_changed? && !placeholder_changed? }

  # Corners and size of a placeholder outline: an octagon about 6 m across
  PLACEHOLDER_METRES = 3
  PLACEHOLDER_CORNERS = 8

  before_save -> { self.rock_id = nil }, if: -> { polygon.nil? }

  after_save -> { Boulder.recompute_topos_later(boulder_ids: [ id ]) }, if: :saved_change_to_polygon?
  after_save :claim_problems_on_outline, if: :saved_change_to_polygon?
  after_save :estimate_problem_locations, if: -> { saved_change_to_polygon? || saved_change_to_location? }

  def display_name
    name.presence || "Boulder ##{id}"
  end

  def placed?
    polygon.present?
  end

  # Gaps between the pieces of one rock up to twice this are drawn as solid rock
  ROCK_GAP_METRES = 0.4

  # Big rocks are split into an outline per face, each a boulder with its own name, problems
  # and photos. Faces sharing a rock_id are drawn joined up on the public map.
  # Makes this boulder's rock exactly itself plus the given outlines. An outline that's newly
  # added brings the rest of its own rock along.
  def set_rock!(others)
    others = others.to_a - [ self ]
    raise ArgumentError, "only outlines on the map can be part of a rock" unless [ self, *others ].all?(&:placed?)
    raise ArgumentError, "boulders are in different areas" if others.any? { |other| other.area_id != area_id }

    transaction do
      joining = others.filter_map(&:rock_id).uniq - [ rock_id ]
      members = ([ self ] + others + area.boulders.where(rock_id: joining).to_a).uniq
      leaving = rock_id ? area.boulders.where(rock_id: rock_id).where.not(id: members).to_a : []
      # One face left behind isn't a group, nor is this one on its own
      key = members.many? ? rock_id || SecureRandom.uuid : nil
      members.each { |boulder| boulder.update!(rock_id: key) }
      leaving.each { |boulder| boulder.update!(rock_id: nil) }
    end
  end

  # The joined-up shapes of the rocks these boulders are faces of: [[rock_id, polygon]].
  # Growing then shrinking the shape closes the gaps between faces; pieces further apart
  # than that stay separate shapes.
  def self.rock_shapes(boulders)
    faces = boulders.select(&:rock_id).group_by(&:rock_id).select { |_, pieces| pieces.many? }.values.flatten
    return [] if faces.empty?

    sql = sanitize_sql_array([ <<~SQL.squish, { ids: faces.map(&:id), gap: ROCK_GAP_METRES } ])
      WITH joined AS (
        SELECT rock_id, ST_Buffer(ST_Buffer(
          ST_Union(ST_MakeValid(ST_Transform(polygon::geometry, 27700))), :gap, 'join=mitre'), -:gap, 'join=mitre') AS shape
        FROM boulders WHERE id IN (:ids) GROUP BY rock_id
      )
      SELECT rock_id, ST_AsText(ST_Transform((ST_Dump(ST_CollectionExtract(shape, 3))).geom, 4326)) FROM joined ORDER BY rock_id
    SQL
    connection.select_rows(sql).map { |rock_id, wkt| [ rock_id, FACTORY.parse_wkt(wkt) ] }
  end

  # An octagon around a point, for a boulder known only by its map pin
  def self.placeholder_polygon(point, metres: PLACEHOLDER_METRES)
    lat_step = metres / 111_320.0
    lon_step = lat_step / Math.cos(point.y * Math::PI / 180)
    corners = (0...PLACEHOLDER_CORNERS).map do |i|
      angle = 2 * Math::PI * i / PLACEHOLDER_CORNERS
      FACTORY.point(point.x + lon_step * Math.cos(angle), point.y + lat_step * Math.sin(angle))
    end
    FACTORY.polygon(FACTORY.linear_ring(corners + [ corners.first ]))
  end

  # Gives a listed boulder with a map pin a placeholder outline at the pin
  def place_at_pin!
    raise ArgumentError, "#{display_name} is already on the map" if placed?
    raise ArgumentError, "#{display_name} has no map pin" if location.nil?

    update!(polygon: Boulder.placeholder_polygon(location), placeholder: true)
  end

  # Estimated problems within this of a pin are taken to be spread round it, and move with it
  FOLLOW_PIN_METRES = 25

  # How far from the rest of the area a hand-set pin may be: further is almost certainly a typo or the wrong crag
  PIN_MAX_METRES_FROM_AREA = 3000

  # Sets (or with nil, clears) the map pin of a boulder that isn't drawn yet, from the boulder
  # editor. A drawn boulder's outline is its position, so it gets no pin.
  def pin_at!(lat, lon)
    raise ArgumentError, "#{display_name} is already drawn: move its outline instead" if placed?
    return update!(location: nil) if lat.nil?

    point = FACTORY.point(lon.to_f, lat.to_f)
    metres = area.metres_to_nearest_mapped(point, except_boulder: self)
    if metres && metres > PIN_MAX_METRES_FROM_AREA
      raise ArgumentError, "That's #{(metres / 1000.0).round(1)} km from #{area.name}. Check the position (latitude first, e.g. 50.60, -3.67)."
    end
    update!(location: point)
  end

  # Gives a problem on this boulder with no location an estimated one from the boulder
  # (see estimated_location_for) and flags it, like Topo#estimate_location!. Returns
  # whether it was located.
  def estimate_location!(problem, cursor: nil)
    return false if problem.location.present? || problem.boulder_id != id

    point = estimated_location_for(problem, cursor: cursor)
    point.present? && GreatBritain.covers_geometry?(point) && problem.update(location: point, location_estimated: true)
  end

  # Where a problem on this boulder goes when nothing better (a photo) says: on the outline
  # near the map pin (or anywhere on it when the pin is off the outline or there's none),
  # else round the pin when the boulder isn't drawn yet. Problems are spread 2 m apart along
  # the outline, skipping spots another problem has; once the outline is full they go in a
  # small spiral round the same spot. near: start from this point instead (it must be
  # within MATCH_METRES of the outline). cursor: a hash shared across calls, so a batch
  # doesn't search the taken spots again for each problem. Nil when the boulder has neither
  # outline nor pin.
  def estimated_location_for(problem, near: nil, cursor: nil)
    anchor = near || estimate_anchor
    return if anchor.nil?

    cursor ||= {}
    cursor[:outline] ||= 0
    cursor[:round] ||= placed? ? 1 : 0 # on a drawn boulder the anchor itself is inside the outline
    while placed? && cursor[:outline] < MAX_SPREAD_TRIES
      point = spread_along_outline(self, anchor, cursor[:outline]) or break
      cursor[:outline] += 1
      return point unless spot_taken?(point, problem)
    end
    loop do
      point = spread_round(anchor, cursor[:round])
      cursor[:round] += 1
      return point unless spot_taken?(point, problem) && cursor[:round] < MAX_SPREAD_TRIES * 3
    end
  end

  # Takes over another boulder (usually an unplaced name from a problem list): its problems,
  # name and photo ties (workbench ties, visitor photos) move onto this one, then it's
  # deleted. Estimated problem locations move onto this outline (hand-placed ones never do).
  # Linked topos follow on the next recompute.
  def absorb!(other)
    raise ArgumentError, "can't absorb itself" if other.id == id
    raise ArgumentError, "boulders are in different areas" if other.area_id != area_id

    transaction do
      taken_over = other.problems.ids
      other.problems.update_all(boulder_id: id)
      Boulder.repoint_photo_ties(from: other.id, to: id, area_id: area_id)
      new_name = other.name
      other.destroy!
      update!(name: new_name) if new_name.present?
      move_estimates_onto_outline(problems.where(id: taken_over)) if placed?
    end
    Boulder.recompute_topos_later(boulder_ids: [ id ])
    self
  end
  after_destroy -> {
    Topo.where(boulder_id: id).update_all(boulder_id: nil, position: nil)
    Boulder.repoint_photo_ties(from: id, to: nil, area_id: area_id)
  }

  # Workbench ties and inbox/visitor GPS matches are ids in topo metadata, and visitor photos
  # name a boulder too: move them to another boulder, or clear them (to: nil)
  def self.repoint_photo_ties(from:, to:, area_id:)
    Topo.where(area_id: area_id).where("metadata::jsonb ->> 'chosen_boulder_id' = :id OR metadata::jsonb ->> 'suggested_boulder_id' = :id", id: from.to_s).find_each do |topo|
      data = topo.metadata.dup
      %w[chosen_boulder_id suggested_boulder_id].each do |key|
        next unless data[key].to_s == from.to_s
        to ? data[key] = to : data.delete(key)
      end
      topo.update_columns(metadata: data)
    end
    PhotoContribution.where(boulder_id: from).update_all(boulder_id: to)
    PhotoContribution.where(gps_boulder_id: from).update_all(gps_boulder_id: to)
  end

  # Puts this boulder's problems back on the list as an unplaced boulder with its name, and
  # clears the name here. Used when an outline was given the wrong listed name. Photos tied
  # by hand to this outline that show those problems go with them. The problems' locations
  # stay where they are until the name is given to another outline (see absorb!).
  def relist!
    raise ArgumentError, "only a named boulder can go back on the list" if name.blank?
    raise ArgumentError, "#{display_name} is already on the list" unless placed?

    transaction do
      listed_name = name
      update!(name: nil)
      # hidden goes too, or a hidden boulder's problems would appear on the public site
      listed = Boulder.create!(area_id: area_id, name: listed_name, hidden: hidden)
      Topo.where(area_id: area_id, id: Line.where(problem_id: problems.select(:id)).select(:topo_id)).
        where("metadata::jsonb ->> 'chosen_boulder_id' = ?", id.to_s).find_each do |topo|
        topo.update_columns(metadata: topo.metadata.merge("chosen_boulder_id" => listed.id))
      end
      problems.update_all(boulder_id: listed.id)
      listed
    end
  end

  # Deletes the outline but keeps the boulder: back on the list to draw, with its name,
  # problems, photo ties and pin.
  def remove_outline!
    raise ArgumentError, "only a named boulder can go back on the list" if name.blank?
    raise ArgumentError, "#{display_name} has no outline" unless placed?

    update!(polygon: nil)
  end

  # Enqueue a topo recompute for the given boulders and for every boulder containing
  # any of the given points, once the current transaction has committed (the job
  # queue lives in a separate database, so it could otherwise run too early).
  def self.recompute_topos_later(boulder_ids: [], points: [])
    ids = boulder_ids.compact
    points.compact.each { |point| ids += containing(point).pluck(:id) }
    ids.uniq!
    return if ids.empty?

    ActiveRecord.after_all_transactions_commit { RecomputeBoulderToposJob.perform_later(ids) }
  end

  def clear_placeholder_when_reshaped
    self.placeholder = false unless moved_whole?(polygon_was, polygon)
  end

  # The same corners, all shifted by the same amount: the editor's drag-whole-outline handle,
  # which moves them in screen pixels, so compared on the web map's (Mercator) grid, to 1 cm
  def moved_whole?(before, after)
    return false if before.nil? || after.nil?

    old_points = before.exterior_ring.points.map { |p| mercator(p) }
    new_points = after.exterior_ring.points.map { |p| mercator(p) }
    return false unless old_points.size == new_points.size

    dx = new_points.first[0] - old_points.first[0]
    dy = new_points.first[1] - old_points.first[1]
    old_points.zip(new_points).all? { |(ox, oy), (nx, ny)| (nx - ox - dx).abs < 0.01 && (ny - oy - dy).abs < 0.01 }
  end

  EARTH_METRES = 6_378_137

  def mercator(point)
    lat = point.y * Math::PI / 180
    [ EARTH_METRES * point.x * Math::PI / 180, EARTH_METRES * Math.log(Math.tan(Math::PI / 4 + lat / 2)) ]
  end

  # The boulder's problems with no location get an estimated one from it, now that it has
  # an outline or pin. When the outline changes (drawn, placed at its pin, dragged whole or
  # reshaped), estimated problems on it are moved onto the new outline, starting from where
  # each was, so they don't sit where the boulder used to be. Hand-placed ones never move.
  def estimate_problem_locations
    cursor = {}
    placed_now = problems.without_location.order(:id).select { |problem| estimate_location!(problem, cursor: cursor) }
    follow_moved_pin(placed_now) if !placed? && saved_change_to_location? && location_before_last_save && location
    return unless saved_change_to_polygon? && placed?

    move_estimates_onto_outline(problems.where.not(id: placed_now), cursor: cursor)
  end

  # Moves those of the given problems whose location is only an estimate onto this outline,
  # each starting from where it was if that's near enough
  def move_estimates_onto_outline(scope, cursor: {})
    scope.with_location.where(location_estimated: true).order(:id).each do |problem|
      point = (estimated_location_for(problem, near: problem.location) if spread_along_outline(self, problem.location, 0)) ||
        estimated_location_for(problem, cursor: cursor)
      problem.move_estimate!(point) unless point.nil? || metres_between(point, problem.location) < 0.5
    end
  end

  # Estimates spread round a pin that has moved go with it, keeping their spacing. Ones further
  # off (e.g. from where a photo was taken) stay: they weren't placed from the pin.
  def follow_moved_pin(skip)
    from = location_before_last_save
    dx = location.x - from.x
    dy = location.y - from.y
    problems.with_location.where(location_estimated: true).where.not(id: skip).
      where("ST_DWithin(problems.location, ST_GeomFromText(?, 4326)::geography, ?)", from.as_text, FOLLOW_PIN_METRES).each do |problem|
      problem.move_estimate!(FACTORY.point(problem.location.x + dx, problem.location.y + dy))
    end
  end

  def estimate_anchor
    return location unless placed?
    return location if location && spread_along_outline(self, location, 0)

    FACTORY.parse_wkt(Boulder.where(id: id).pick(Arel.sql("ST_AsText(ST_PointOnSurface(polygon::geometry))")))
  end

  # Located problems on this outline that have no boulder yet now belong to it. Problems
  # already assigned elsewhere (by a list or by hand) are left alone.
  def claim_problems_on_outline
    return if polygon.nil?

    Problem.where(area_id: area_id, boulder_id: nil).
      where("ST_DWithin(ST_GeomFromText(?, 4326), location::geometry, ?)", polygon.as_text, TOLERANCE).
      update_all(boulder_id: id)
  end

  # Links this boulder's topos to it (topos.boulder_id) and orders them (topos.position)
  # by walking its problems anti-clockwise, starting after the biggest angular gap
  # (the gap is the "back" of the boulder, so we start from the leftmost problem).
  def recompute_topos!
    with_lock do
      Topo.where(boulder_id: id).update_all(boulder_id: nil, position: nil)
      next if polygon.nil?

      centroid = Boulder.where(id: id).pick(Arel.sql("ST_AsText(ST_Centroid(polygon::geometry))"))

      problems = Problem.
        select("problems.*, degrees(ST_Azimuth(ST_GeomFromText(#{Boulder.connection.quote(centroid)}, 4326), location::geometry)) AS degrees").
        where("ST_DWithin(ST_GeomFromText(?, 4326), location::geometry, ?)", polygon.as_text, TOLERANCE).
        order("degrees ASC").to_a

      if problems.length >= 2
        gaps = problems.each_cons(2).map { |a, b| b.degrees.to_f - a.degrees.to_f }
        gaps << (problems.first.degrees.to_f + 360 - problems.last.degrees.to_f)

        idx = gaps.each_with_index.max_by { |gap, _| gap }.last
        problems = Array.new(problems.length) { |i| problems[(idx - i) % problems.length] }
      end

      positions = {}
      problems.each_with_index do |problem, index|
        topo_id = problem.lines.published.first&.topo_id
        positions[topo_id] ||= index if topo_id
      end

      positions.each do |topo_id, position|
        Topo.where(id: topo_id).update_all(boulder_id: id, position: position)
      end
    end
  end
end
