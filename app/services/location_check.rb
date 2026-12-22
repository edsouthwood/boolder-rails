# Problems and boulders whose position looks obviously wrong, for the Locations tab of an area's
# admin pages: far from the rest of the crag (a stray photo GPS fix, a typo in one figure, a
# pin dropped on the wrong tor), or outside Great Britain (saved before that was refused).
#
# "The rest of the crag" is the median of everything mapped there: located problems (hidden
# and estimated ones too), boulder outlines and pins. A median, not the nearest neighbour,
# because wrong spots come in pairs: two problems estimated from one photo sit a metre apart,
# 4 km from their crag. It takes MIN_POINTS mapped things for a crag to have a middle at all.
# Parking isn't checked for distance: it's often a kilometre or two from the climbing.
class LocationCheck
  # The widest crag on bowda spreads about 700 m from its middle (2026-12)
  MAX_METRES = 1500
  MIN_POINTS = 3

  Suspect = Data.define(:record, :metres, :outside_gb) do
    def problem? = record.is_a?(Problem)
    def kind = problem? ? "Problem" : "Boulder"
    def estimated? = problem? && record.location_estimated?
  end

  # { area_id => number of suspects } for areas with any
  def self.counts(area_ids)
    rows(area_ids).each_with_object(Hash.new(0)) { |row, counts| counts[row["area_id"]] += 1 }
  end

  # Suspects in one area, furthest first (outside Great Britain at the top)
  def self.for_area(area)
    rows = rows([ area.id ])
    problems = Problem.where(id: rows.select { |r| r["kind"] == "Problem" }.map { |r| r["id"] }).includes(:boulder).index_by(&:id)
    boulders = Boulder.where(id: rows.select { |r| r["kind"] == "Boulder" }.map { |r| r["id"] }).index_by(&:id)
    rows.filter_map do |row|
      record = (row["kind"] == "Problem" ? problems : boulders)[row["id"]] or next
      Suspect.new(record: record, metres: row["metres"]&.round, outside_gb: row["outside_gb"])
    end.sort_by { |s| [ s.outside_gb ? 0 : 1, -(s.metres || 0) ] }
  end

  def self.rows(area_ids)
    ids = Array(area_ids).map(&:to_i)
    return [] if ids.empty?

    sql = ActiveRecord::Base.sanitize_sql([ <<~SQL, ids: ids, max: MAX_METRES, min: MIN_POINTS ])
      WITH box AS (SELECT ST_MakeEnvelope(#{GreatBritain::BOX.join(", ")}, 4326) AS g),
      pts AS (
        SELECT 'Problem' AS kind, id, area_id, location::geometry AS g FROM problems
          WHERE location IS NOT NULL AND area_id IN (:ids)
        UNION ALL
        SELECT 'Boulder', id, area_id, ST_Centroid(polygon::geometry) FROM boulders
          WHERE polygon IS NOT NULL AND area_id IN (:ids)
        UNION ALL
        SELECT 'Boulder', id, area_id, location::geometry FROM boulders
          WHERE polygon IS NULL AND location IS NOT NULL AND area_id IN (:ids)
      ),
      middles AS (
        SELECT area_id, ST_SetSRID(ST_MakePoint(
            percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(pts.g)),
            percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(pts.g))), 4326)::geography AS middle
        FROM pts, box WHERE ST_Intersects(pts.g, box.g)
        GROUP BY area_id HAVING COUNT(*) >= :min
      ),
      measured AS (
        SELECT pts.kind, pts.id, pts.area_id, NOT ST_Intersects(pts.g, box.g) AS outside_gb,
          ST_Distance(pts.g::geography, middles.middle) AS metres
        FROM pts CROSS JOIN box LEFT JOIN middles USING (area_id)
      )
      SELECT * FROM measured WHERE outside_gb OR metres > :max
    SQL
    ActiveRecord::Base.connection.select_all(sql).to_a
  end
  private_class_method :rows
end
