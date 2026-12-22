# The box every position on this site must fall in. Everything bowda covers is in Great
# Britain, so a point outside it is a mistake: latitude and longitude typed the wrong way
# round, a stray GPS fix, a sign dropped (3.9 for -3.9). The box is generous (it takes in the
# Isles of Scilly, Shetland and, being a rectangle, Ireland): it is there to catch the
# obviously wrong, not to police the edges. Nearer misses (a spot in the wrong valley) are
# for LocationCheck.
module GreatBritain
  WEST, SOUTH, EAST, NORTH = -8.7, 49.8, 2.0, 60.9
  # W, S, E, N, as ST_MakeEnvelope takes them
  BOX = [ WEST, SOUTH, EAST, NORTH ].freeze

  def self.cover?(lat, lon)
    lat.to_f.between?(SOUTH, NORTH) && lon.to_f.between?(WEST, EAST)
  end

  # Every point of an RGeo geometry (point, polygon, line) is in the box
  def self.covers_geometry?(geometry)
    points(geometry).all? { |point| cover?(point.y, point.x) }
  end

  # What's wrong with a geometry outside the box, worded for the person who typed it
  def self.problem_with(geometry)
    stray = points(geometry).find { |point| !cover?(point.y, point.x) } or return
    lat, lon = stray.y.round(5), stray.x.round(5)
    if cover?(lon, lat)
      "is outside Great Britain (#{lat}, #{lon}): latitude and longitude look the wrong way round. " \
        "Latitude comes first and is the bigger number, e.g. 50.60, -3.67"
    elsif cover?(lat, -lon)
      "is outside Great Britain (#{lat}, #{lon}): the longitude needs a minus sign (west of Greenwich), e.g. 50.60, -3.67"
    else
      "is outside Great Britain (#{lat}, #{lon}). Check the position: latitude first, e.g. 50.60, -3.67"
    end
  end

  def self.points(geometry)
    return [] if geometry.nil?

    type = geometry.geometry_type
    if type == RGeo::Feature::Point then [ geometry ]
    elsif type == RGeo::Feature::Polygon then geometry.exterior_ring.points
    elsif type.subtype_of?(RGeo::Feature::LineString) then geometry.points
    elsif type.subtype_of?(RGeo::Feature::GeometryCollection) then geometry.flat_map { |part| points(part) }
    else []
    end
  end
  private_class_method :points
end
