# Spots for estimated problem locations (see Topo#estimated_location_for and
# Boulder#estimated_location_for): spread along a boulder's outline or round a point, so
# problems estimated together don't sit on one spot, skipping spots another problem has.
module SpreadsEstimates
  extend ActiveSupport::Concern

  # Gap between problems estimated together, so they don't sit on one spot
  SPREAD_METRES = 2
  # A spot with a problem closer than this is taken; give up looking for a free one after so many
  TAKEN_METRES = 1
  MAX_SPREAD_TRIES = 20

  # The nth spot along the boulder's outline from the point nearest the anchor: 0, +2 m,
  # -2 m, +4 m… Nil when the anchor is too far from the outline to be about this boulder.
  def spread_along_outline(boulder, anchor, nth)
    step = (nth + 1) / 2 * SPREAD_METRES * (nth.odd? ? 1 : -1)
    sql = Boulder.sanitize_sql_array([ <<~SQL, anchor.as_text, step, Boulder::MATCH_METRES ])
      WITH ring AS (
        SELECT ST_ExteriorRing(polygon::geometry) AS line, polygon,
               ST_GeomFromText(?, 4326) AS anchor, ?::float AS step
        FROM boulders WHERE id = #{boulder.id.to_i}
      ), at AS (
        SELECT line, ST_LineLocatePoint(line, ST_ClosestPoint(line, anchor)) + step / NULLIF(ST_Length(line::geography), 0) AS f
        FROM ring WHERE ST_DWithin(polygon, anchor::geography, ?)
      )
      SELECT ST_AsText(ST_LineInterpolatePoint(line, f - floor(f))) FROM at
    SQL
    wkt = Boulder.connection.select_value(sql)
    wkt && FACTORY.parse_wkt(wkt)
  end

  # The nth spot of a sunflower spiral round the anchor (the 0th is the anchor itself)
  def spread_round(anchor, nth)
    return anchor if nth.zero?

    radius = SPREAD_METRES * 0.75 * Math.sqrt(nth)
    angle = nth * 137.508 * Math::PI / 180
    metres_per_degree = 111_320.0
    FACTORY.point(anchor.lon + radius * Math.sin(angle) / (metres_per_degree * Math.cos(anchor.lat * Math::PI / 180)),
                  anchor.lat + radius * Math.cos(angle) / metres_per_degree)
  end

  def spot_taken?(point, problem)
    Problem.where.not(id: problem.id).
      where("ST_DWithin(location, ST_GeogFromText(?), ?)", "SRID=4326;#{point.as_text}", TAKEN_METRES).exists?
  end

  def metres_between(a, b)
    rad = Math::PI / 180
    dlat = (b.lat - a.lat) * rad
    dlon = (b.lon - a.lon) * rad
    h = Math.sin(dlat / 2)**2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dlon / 2)**2
    2 * 6_371_000 * Math.asin(Math.sqrt(h))
  end
end
