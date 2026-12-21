# /area-labels.geojson: one point per published crag for the zoomed-out map, plus one per
# crag group (kind: "group"). A grouped crag carries groupId; the map shows the group's
# point instead of its crags until zoom 12 (map_layers.js areaVisibilityFilter).
#
# Hulls (CragHulls) ride along as polygons: kind "hull" per crag, "groupHull" per group, with
# no `path`, so offline search skips them. A hull and its point carry shapeZoom, the zoom from
# which the hull is big enough to replace the circle.
class AreaLabelsController < ApplicationController
  # Group hulls cover ground between crags, so only from here (map_layers.js GROUP_HULL_MIN_ZOOM)
  GROUP_HULL_MIN_ZOOM = 10

  def index
    factory = RGeo::GeoJSON::EntityFactory.instance
    areas = Area.published.includes(:cluster).to_a
    problem_counts = Problem.shown.where(area_id: areas.map(&:id)).group(:area_id).count
    hulls = CragHulls.crags(areas.map(&:id))
    hull_features = []

    area_features = areas.filter_map do |area|
      b = area.bounds
      next unless b[:south_west] && b[:north_east]

      properties = {
        name:         area.name,
        # Area page URL, for offline search results.
        path:         area_path(area),
        priority:     area.priority,
        problemCount: problem_counts.fetch(area.id, 0),
        southWestLon: b[:south_west].lon,
        southWestLat: b[:south_west].lat,
        northEastLon: b[:north_east].lon,
        northEastLat: b[:north_east].lat
      }
      properties[:groupId] = area.cluster_id if area.cluster_id

      if (hull = hulls[area.id])
        properties[:shapeZoom] = CragHulls.shape_zoom(hull[:diameter_m], b[:south_west].lat, min: 12, max: 15)
        hull_features << factory.feature(hull[:geometry], "hull-#{area.id}", properties.except(:path, :priority, :problemCount).merge(kind: "hull"))
      end

      factory.feature(center(b[:south_west].lon, b[:south_west].lat, b[:north_east].lon, b[:north_east].lat), area.id, properties)
    end

    group_features = areas.select(&:cluster).group_by(&:cluster).filter_map do |group, crags|
      b = group.serialized_bounds
      next unless b

      bounds = {
        southWestLon: b[:south_west][:lng],
        southWestLat: b[:south_west][:lat],
        northEastLon: b[:north_east][:lng],
        northEastLat: b[:north_east][:lat]
      }
      extra = {}
      if (hull = CragHulls.group(crags.filter_map { |crag| hulls[crag.id] }))
        extra[:shapeZoom] = CragHulls.shape_zoom(hull[:diameter_m], b[:south_west][:lat], min: GROUP_HULL_MIN_ZOOM, max: 11, min_pixels: CragHulls::GROUP_MIN_PIXELS)
        hull_features << factory.feature(hull[:geometry], "grouphull-#{group.id}", { kind: "groupHull", name: group.name, **bounds, **extra })
      end

      factory.feature(center(b[:south_west][:lng], b[:south_west][:lat], b[:north_east][:lng], b[:north_east][:lat]), "group-#{group.id}", {
        kind:         "group",
        name:         group.name,
        path:         cluster_path(group),
        priority:     crags.map(&:priority).min,
        problemCount: crags.sum { |crag| problem_counts.fetch(crag.id, 0) },
        **bounds,
        **extra
      })
    end

    feature_collection = factory.feature_collection(area_features + group_features + hull_features)

    respond_to do |format|
      format.geojson do
        render json: RGeo::GeoJSON.encode(feature_collection).to_json
      end
    end
  end

  private

  def center(sw_lon, sw_lat, ne_lon, ne_lat)
    FACTORY.point((sw_lon + ne_lon) / 2.0, (sw_lat + ne_lat) / 2.0)
  end
end
