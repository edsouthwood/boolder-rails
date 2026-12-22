class PoiRoute < ApplicationRecord
  belongs_to :area
  belongs_to :poi

  audited

  TRANSPORT_VALUES = %w[walking bike]

  # A suggested approach: a line from the parking to the crag (admins draw it or upload GPX).
  # Not a right of way; the public map says so (map_layers.js approachPopupHtml).
  MAX_PATH_POINTS = 1000
  # Every point of a path must be this close to the crag's outlines (a typo'd point, or a
  # GPX file for the wrong walk, would otherwise draw a line across the county)
  PATH_REACH_METRES = 5000
  # A path starting further than this from its parking gets a warning in admin
  FAR_START_METRES = 300

  before_validation :distance_from_path
  before_validation :distance_as_the_crow_flies, if: -> { distance.blank? }
  validate :path_is_sensible
  validates :path, in_great_britain: true

  validates :transport, inclusion: { in: TRANSPORT_VALUES }
  validates :distance, numericality: { only_integer: true, greater_than: 0, less_than: 50_000 }
  validates :poi_id, uniqueness: { scope: :area_id, message: "is already listed for this crag" }

  def bike?
    transport.to_s == "bike"
  end

  def walking?
    transport.to_s == "walking"
  end

  def distance_in_minutes
    if transport.to_s == "bike"
      friendly_round(distance.to_f / 240)
    else
      friendly_round(distance.to_f / 80)
    end
  end

  # Path from JSON [[lon, lat], ...] as the approach editor sends it. Blank clears the path;
  # anything unreadable is kept as an error rather than silently dropped.
  def path_json=(json)
    @path_json_error = nil
    return self.path = nil if json.blank?

    coords = JSON.parse(json)
    raise ArgumentError unless coords.is_a?(Array) && coords.all? { |c| c.is_a?(Array) && c.size >= 2 && c.first(2).all?(Numeric) }

    @path_json_error = "has a point off the map" unless coords.all? { |lon, lat| lon.between?(-180, 180) && lat.between?(-90, 90) }
    @path_json_error ||= "has too many points (at most #{MAX_PATH_POINTS})" if coords.size > MAX_PATH_POINTS
    @path_json_error ||= "needs at least 2 points" if coords.size < 2
    self.path = FACTORY.line_string(coords.map { |lon, lat| FACTORY.point(lon, lat) }) unless @path_json_error
  rescue JSON::ParserError, ArgumentError, RGeo::Error::RGeoError
    @path_json_error = "couldn't be read"
  end

  def path_json
    path && path.points.map { |pt| [ pt.lon.round(6), pt.lat.round(6) ] }.to_json
  end

  def starts_far_from_parking?
    return false unless path && poi&.location

    path.start_point.distance(poi.location) > FAR_START_METRES
  end

  def description
    "#{poi.name} (#{distance_in_minutes} min)"
  end

  private

  def distance_from_path
    self.distance = path.length.round if path
  end

  # No distance typed and no path: the straight line from the parking to the nearest boulder
  # outline (or the crag's middle, with none drawn yet). Short of the real walk, but close
  # enough for the rounded walking time; drawing a path replaces it.
  def distance_as_the_crow_flies
    return unless area && poi&.location

    point = PoiRoute.sanitize_sql([ "ST_GeogFromText(?)", poi.location.as_text ])
    nearest = area.boulders.where.not(polygon: nil).minimum(Arel.sql("ST_Distance(polygon, #{point})"))
    nearest ||= begin
      sw, ne = area.bounds.values_at(:south_west, :north_east)
      poi.location.distance(FACTORY.point((sw.lon + ne.lon) / 2, (sw.lat + ne.lat) / 2)) if sw && ne
    end
    self.distance = [ nearest.to_f.round, 1 ].max if nearest
  end

  def path_is_sensible
    return errors.add(:path, @path_json_error) if @path_json_error
    return unless path

    errors.add(:path, "needs at least 2 points") if path.num_points < 2
    errors.add(:path, "has too many points (at most #{MAX_PATH_POINTS})") if path.num_points > MAX_PATH_POINTS
    return unless area && will_save_change_to_path? && path.num_points >= 2
    # No outlines yet: nothing to measure against, so allow it
    return unless area.boulders.where.not(polygon: nil).exists?

    sql = PoiRoute.sanitize_sql([ <<~SQL, area: area.id, path: path.as_text, reach: PATH_REACH_METRES ])
      SELECT bool_and(EXISTS (
        SELECT 1 FROM boulders b
        WHERE b.area_id = :area AND b.polygon IS NOT NULL
          AND ST_DWithin(b.polygon, (dp).geom::geography, :reach)))
      FROM ST_DumpPoints(ST_GeomFromText(:path, 4326)) dp
    SQL
    near = ActiveModel::Type::Boolean.new.cast(PoiRoute.connection.select_value(sql))
    errors.add(:path, "goes more than #{PATH_REACH_METRES / 1000} km from the crag") unless near
  end

  def friendly_round(n)
    if n <= 2
      2
    else
      round_up(n.round, 5)
    end
  end

  def round_up(n, increment)
    increment * ((n + increment - 1) / increment)
  end
end
