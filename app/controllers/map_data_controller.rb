class MapDataController < ApplicationController
  def index
    factory = RGeo::GeoJSON::EntityFactory.instance

    problems = Problem.shown.with_location.joins(:area).includes(:area, :boulder).where(areas: { published: true })
    boulders = Boulder.placed.shown.joins(:area).where(areas: { published: true })

    # Optionally scope to a single area (used by the contribution location picker) to keep
    # the payload small.
    if params[:area_id].present?
      problems = problems.where(area_id: params[:area_id])
      boulders = boulders.where(area_id: params[:area_id])
    end

    # As the boulders page counts them: problems with a location (map popups link there)
    boulder_counts = problems.map(&:boulder_id).tally

    problem_features = problems.map do |problem|
      # Circuit fields are dropped when the problem has no circuit rather than sent
      # as null. MapLibre's ["has", ...] is true for a key that *exists* with a null
      # value, so emitting nulls put every problem down the circuit branches of the
      # `problems` layer: max-zoom dot radius 16 instead of 10, circuit sort order,
      # and an empty text label drawn per problem from zoom 19. Dartmoor runs without
      # circuits, but these still populate if circuits are ever added back.
      circuit = {
        circuitColor: problem.circuit&.color,
        circuitNumber: problem.circuit_number_simplified,
        circuitId: problem.circuit_id_simplified
      }.compact

      hash = {
        id: problem.id,
        name: problem.name_with_fallback,
        grade: problem.grade,
        steepness: problem.steepness,
        # For offline search results ("Bonehill" next to the problem name).
        area_name: problem.area.name,
        **circuit,
        **boulder_link(problem, boulder_counts),
        # Canonical problem page URL — lets the map link directly (no redirect hop) so the
        # page works offline from the pre-downloaded cache.
        path: helpers.problem_friendly_path(problem)
      }.with_indifferent_access.deep_transform_keys { |key| key.camelize(:lower) }

      factory.feature(problem.location, problem.id, hash)
    end

    # boulderName, not name: offline search reads `name` off every feature
    # An outline with a rockId is one face of a rock: the map draws the rock's joined-up shape
    # (kind "rock") in its place, and keeps the face for its name
    rock_shapes = Boulder.rock_shapes(boulders)
    rock_ids = rock_shapes.map(&:first).to_set
    boulder_features = boulders.map do |boulder|
      factory.feature(boulder.polygon, boulder.id, {
        boulderId: boulder.id, boulderName: boulder.name, rockId: (boulder.rock_id if rock_ids.include?(boulder.rock_id))
      }.compact)
    end
    boulder_features += rock_shapes.map.with_index { |(_, shape), i| factory.feature(shape, "rock-#{i}", { kind: "rock" }) }

    feature_collection = factory.feature_collection(problem_features + boulder_features + parking_features(factory))

    respond_to do |format|
      format.geojson do
        render json: RGeo::GeoJSON.encode(feature_collection).to_json
      end
    end
  end

  private

  # What the popup for overlapping problems needs to link to their boulder. Not boulderId /
  # boulderName, which mark the outlines.
  def boulder_link(problem, counts)
    return {} unless problem.boulder

    {
      onBoulder: problem.boulder.name.presence,
      boulderPath: area_boulders_path(problem.area, anchor: "boulder-#{problem.boulder_id}"),
      boulderProblemCount: counts[problem.boulder_id]
    }.compact
  end

  # One point per parking spot serving a published crag, and a line per suggested approach.
  # `kind` keeps them off the problem layers (map_layers.js), and they carry no `name`, `id`
  # or `path`, which offline search and the report form read off problem features.
  def parking_features(factory)
    routes = PoiRoute.joins(:area, :poi).includes(:area, :poi).where(areas: { published: true }).where.not(pois: { location: nil })
    routes = routes.where(area_id: params[:area_id]) if params[:area_id].present?

    approaches = routes.select(&:path).map do |route|
      factory.feature(route.path, "approach-#{route.id}", {
        kind: "approach",
        areaName: route.area.name,
        minutes: route.distance_in_minutes,
        transport: route.transport
      })
    end

    approaches + routes.group_by(&:poi).map do |poi, poi_routes|
      serves = poi_routes.sort_by(&:distance).map { |route| "#{route.area.name} (#{route.distance_in_minutes} min #{route.bike? ? "by bike" : "walk"})" }
      factory.feature(poi.location, "poi-#{poi.id}", {
        kind: poi.poi_type,
        parkingName: poi.short_name.presence || poi.name,
        gridRef: poi.grid_reference&.to_s,
        directionsUrl: poi.directions_url,
        serves: serves.join(", ")
      }.compact)
    end
  end
end
