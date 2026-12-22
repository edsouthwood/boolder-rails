class Poi < ApplicationRecord
  has_many :poi_routes
  has_many :areas, through: :poi_routes

  include Geolocatable
  geolocatable :location

  audited

  TYPE_VALUES = %w[parking train_station]

  validates :poi_type, inclusion: { in: TYPE_VALUES }
  validates :name, :location, presence: true
  validates :location, in_great_britain: true

  # Parking within `metres` of a crag's middle, nearest first, for picking an existing spot
  def self.near_area(area, metres: 2000)
    sw, ne = area.bounds.values_at(:south_west, :north_east)
    return none unless sw && ne

    middle = "POINT(#{(sw.lon + ne.lon) / 2.0} #{(sw.lat + ne.lat) / 2.0})"
    point = sanitize_sql_array([ "ST_GeogFromText(?)", middle ])
    where("ST_DWithin(location, #{point}, ?)", metres).order(Arel.sql("ST_Distance(location, #{point})"))
  end

  # Google Maps directions to here, from wherever the phone is
  def directions_url
    "https://www.google.com/maps/dir/?api=1&destination=#{location.lat},#{location.lon}" if location
  end

  # An area admin may move or rename a spot only when every crag it serves is theirs:
  # otherwise they'd change another crag's parking. A spot no crag uses yet is anyone's.
  def editable_by?(admin_user)
    admin_user.super_admin? || areas.distinct.pluck(:slug).all? { |slug| admin_user.can_access_area?(slug) }
  end

  scope :train_station, -> { where(poi_type: "train_station") }
  scope :parking, -> { where(poi_type: "parking") }

  # Six-figure OS grid reference (100m), enough to find a car park on the map.
  def grid_reference
    GridReference.from_point(location)
  end

  def parking?
    poi_type.to_s == "parking"
  end

  def train_station?
    poi_type.to_s == "train_station"
  end
end
