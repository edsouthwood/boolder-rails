# Hulls for the zoomed-out public map (AreaLabelsController): one shape round each crag's
# climbing, and one round each crag group's crags. They replace a crag's circle once they're
# big enough to see (shapeZoom, map_layers.js).
#
# Only what the public may see shapes a hull: shown outlines and pins, and shown located
# problems. A boulder ticked "Leave out of crag hull" (an outlier) is left out, problems and all.
# Estimated problem locations are left out too: on a drawn boulder they sit inside its outline
# anyway, and on an unplaced one they can come from a photo's GPS, which may be far off.
# So are points outside Great Britain (GB_BOX), which can only be typing mistakes.
# Built in metres on the British National Grid (EPSG:27700), then returned as lon/lat.
class CragHulls
  CRAG_MARGIN_M = 25
  GROUP_MARGIN_M = 50
  # ST_ConcaveHull: 1 is the convex hull, lower follows the boulders more closely
  CONCAVITY = 0.5
  SIMPLIFY_M = 3
  # Points outside Great Britain (lat/lon typed the wrong way round, a stray GPS fix) are
  # left out: one of them would stretch the hull across continents. Saving one is refused
  # now (InGreatBritainValidator), so this only guards against rows from before that.
  GB_BOX = GreatBritain::BOX

  # area_id => { geometry: RGeo (lon/lat), diameter_m: }
  def self.crags(area_ids)
    ids = Array(area_ids).map(&:to_i)
    return {} if ids.empty?

    sql = ActiveRecord::Base.sanitize_sql([ <<~SQL, ids: ids ])
      WITH pts AS (
        SELECT area_id, polygon::geometry AS g FROM boulders
          WHERE polygon IS NOT NULL AND NOT hidden AND NOT ignore_for_area_hull AND area_id IN (:ids)
        UNION ALL
        SELECT area_id, location::geometry FROM boulders
          WHERE location IS NOT NULL AND NOT hidden AND NOT ignore_for_area_hull AND area_id IN (:ids)
        UNION ALL
        SELECT p.area_id, p.location::geometry FROM problems p
          LEFT JOIN boulders b ON b.id = p.boulder_id
          WHERE p.location IS NOT NULL AND NOT p.hidden AND NOT p.location_estimated AND p.area_id IN (:ids)
            AND (b.id IS NULL OR (NOT b.hidden AND NOT b.ignore_for_area_hull))
      ),
      hulls AS (
        SELECT area_id,
          ST_SimplifyPreserveTopology(
            ST_Buffer(ST_ConcaveHull(ST_Collect(ST_Transform(g, 27700)), #{CONCAVITY}), #{CRAG_MARGIN_M}, 'quad_segs=4'),
            #{SIMPLIFY_M}) AS h
        FROM pts WHERE ST_Intersects(g, ST_MakeEnvelope(#{GB_BOX.join(", ")}, 4326)) GROUP BY area_id
      )
      SELECT area_id, ST_AsText(ST_Transform(h, 4326)), ST_Length(ST_BoundingDiagonal(h)) FROM hulls
    SQL
    rows = ActiveRecord::Base.connection.select_rows(sql)
    rows.to_h { |id, wkt, diagonal| [ id.to_i, { geometry: FACTORY.parse_wkt(wkt), diameter_m: diagonal.to_f } ] }
  end

  # One hull round a group's crag hulls (it covers ground between crags too: Ed's call).
  # crag_hulls: the result of .crags; returns { geometry:, diameter_m: } or nil
  def self.group(crag_hulls)
    shapes = crag_hulls.map { |h| h[:geometry] }
    return nil if shapes.empty?

    sql = ActiveRecord::Base.sanitize_sql([ <<~SQL, wkts: shapes.map(&:as_text) ])
      WITH g AS (
        SELECT ST_Buffer(ST_ConvexHull(ST_Collect(ST_Transform(ST_GeomFromText(w, 4326), 27700))), #{GROUP_MARGIN_M}, 'quad_segs=4') AS h
        FROM unnest(ARRAY[:wkts]::text[]) AS w
      )
      SELECT ST_AsText(ST_Transform(h, 4326)), ST_Length(ST_BoundingDiagonal(h)) FROM g
    SQL
    wkt, diagonal = ActiveRecord::Base.connection.select_rows(sql).first
    { geometry: FACTORY.parse_wkt(wkt), diameter_m: diagonal.to_f }
  end

  # The first whole map zoom at which a hull is at least min_pixels wide, within min..max.
  # MapLibre's world is 512 px wide at zoom 0; width is taken as the box diagonal / sqrt 2.
  # Group hulls are drawn faintly, so they need more room (GROUP_MIN_PIXELS) to read.
  MIN_PIXELS = 12
  GROUP_MIN_PIXELS = 40
  def self.shape_zoom(diameter_m, lat, min:, max:, min_pixels: MIN_PIXELS)
    metres_per_px_z0 = 40_075_016.686 * Math.cos(lat * Math::PI / 180) / 512
    width = diameter_m / Math.sqrt(2)
    return max unless width.positive?

    Math.log2(min_pixels * metres_per_px_z0 / width).ceil.clamp(min, max)
  end
end
