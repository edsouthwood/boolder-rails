# /area-labels.geojson: one point per published crag for the zoomed-out map, plus one per
# crag group (kind: "group"). A grouped crag carries groupId; the map shows the group's
# point instead of its crags until zoom 12 (map_layers.js areaVisibilityFilter).
class AreaLabelsController < ApplicationController
  def index
    factory = RGeo::GeoJSON::EntityFactory.instance
    areas = Area.published.includes(:cluster).to_a
    problem_counts = Problem.shown.where(area_id: areas.map(&:id)).group(:area_id).count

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

      factory.feature(center(b[:south_west].lon, b[:south_west].lat, b[:north_east].lon, b[:north_east].lat), area.id, properties)
    end

    group_features = areas.select(&:cluster).group_by(&:cluster).filter_map do |group, crags|
      b = group.serialized_bounds
      next unless b

      factory.feature(center(b[:south_west][:lng], b[:south_west][:lat], b[:north_east][:lng], b[:north_east][:lat]), "group-#{group.id}", {
        kind:         "group",
        name:         group.name,
        path:         cluster_path(group),
        priority:     crags.map(&:priority).min,
        problemCount: crags.sum { |crag| problem_counts.fetch(crag.id, 0) },
        southWestLon: b[:south_west][:lng],
        southWestLat: b[:south_west][:lat],
        northEastLon: b[:north_east][:lng],
        northEastLat: b[:north_east][:lat]
      })
    end

    feature_collection = factory.feature_collection(area_features + group_features)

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
