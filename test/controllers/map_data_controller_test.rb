require "test_helper"

class MapDataControllerTest < ActionDispatch::IntegrationTest
  def square(lon, lat)
    f = RGeo::Geographic.spherical_factory(srid: 4326)
    f.polygon(f.linear_ring([
      f.point(lon, lat), f.point(lon, lat + 0.001),
      f.point(lon + 0.001, lat + 0.001), f.point(lon + 0.001, lat), f.point(lon, lat)
    ]))
  end

  setup do
    @area_a = Area.create!(name: "A", slug: "map-data-a", published: true)
    @area_b = Area.create!(name: "B", slug: "map-data-b", published: true)
    @boulder_a = @area_a.boulders.create!(polygon: square(-4.0, 50.5))
    @boulder_b = @area_b.boulders.create!(polygon: square(-3.8, 50.6))
  end

  test "boulders that aren't drawn yet are left out" do
    @area_a.boulders.create!(name: "Not drawn")
    get map_data_url(format: :geojson, area_id: @area_a.id)

    assert_response :success
    features = JSON.parse(response.body)["features"]
    assert features.all? { |f| f["geometry"] }
    assert_equal [ @boulder_a.id ], features.filter_map { |f| f.dig("properties", "boulderId") }
  end

  test "named boulders carry their name for the map labels" do
    @boulder_a.update!(name: "Photo Arête")
    get map_data_url(format: :geojson, area_id: @area_a.id)

    boulder = JSON.parse(response.body)["features"].find { |f| f.dig("properties", "boulderId") == @boulder_a.id }
    assert_equal "Photo Arête", boulder.dig("properties", "boulderName")
    assert_nil boulder.dig("properties", "name"), "not `name`, which offline search reads"
  end

  test "scopes boulders to the requested area" do
    get map_data_url(format: :geojson, area_id: @area_a.id)
    assert_response :success

    boulder_ids = JSON.parse(response.body)["features"]
      .select { |f| f.dig("geometry", "type") == "Polygon" }
      .map { |f| f.dig("properties", "boulderId") }

    assert_includes boulder_ids, @boulder_a.id
    assert_not_includes boulder_ids, @boulder_b.id
  end

  test "returns all published areas when no area_id is given" do
    get map_data_url(format: :geojson)
    assert_response :success

    boulder_ids = JSON.parse(response.body)["features"]
      .select { |f| f.dig("geometry", "type") == "Polygon" }
      .map { |f| f.dig("properties", "boulderId") }

    assert_includes boulder_ids, @boulder_a.id
    assert_includes boulder_ids, @boulder_b.id
  end

  test "parking for published crags comes as its own kind of point, off the problem keys" do
    parking = Poi.create!(name: "Haytor lower car park", short_name: "Haytor", poi_type: "parking", location: FACTORY.point(-3.748, 50.579))
    PoiRoute.create!(area: @area_a, poi: parking, distance: 400, transport: "walking")
    hidden = Area.create!(name: "Hidden", slug: "map-data-hidden", published: false)
    PoiRoute.create!(area: hidden, poi: Poi.create!(name: "Secret", location: FACTORY.point(-3.7, 50.6)), distance: 300, transport: "walking")

    get map_data_url(format: :geojson)
    spots = JSON.parse(response.body)["features"].select { |f| f.dig("properties", "kind") }

    assert_equal 1, spots.size, "unpublished crags' parking stays off the map"
    props = spots.first["properties"]
    assert_equal "parking", props["kind"]
    assert_equal "Haytor", props["parkingName"]
    assert_equal "A (5 min walk)", props["serves"]
    assert_match %r{\Ahttps://www.google.com/maps/dir/}, props["directionsUrl"]
    assert_equal "Point", spots.first.dig("geometry", "type")
    %w[name id path grade].each { |key| assert_nil props[key], "no `#{key}`: problem readers use it" }
  end

  test "a spot serving two crags is one point naming both" do
    parking = Poi.create!(name: "Lay-by", poi_type: "parking", location: FACTORY.point(-3.9, 50.55))
    PoiRoute.create!(area: @area_a, poi: parking, distance: 1200, transport: "walking")
    PoiRoute.create!(area: @area_b, poi: parking, distance: 150, transport: "walking")

    get map_data_url(format: :geojson)
    spots = JSON.parse(response.body)["features"].select { |f| f.dig("properties", "kind") }
    assert_equal [ "B (2 min walk), A (15 min walk)" ], spots.map { |f| f.dig("properties", "serves") }

    get map_data_url(format: :geojson, area_id: @area_a.id)
    spots = JSON.parse(response.body)["features"].select { |f| f.dig("properties", "kind") }
    assert_equal [ "A (15 min walk)" ], spots.map { |f| f.dig("properties", "serves") }
  end

  test "a suggested approach comes as a line with its walking time" do
    parking = Poi.create!(name: "Lay-by", poi_type: "parking", location: FACTORY.point(-4.003, 50.5))
    PoiRoute.create!(area: @area_a, poi: parking, transport: "walking",
      path_json: [ [ -4.003, 50.5 ], [ -4.0, 50.5 ] ].to_json)
    PoiRoute.create!(area: @area_b, poi: parking, transport: "walking", distance: 100)

    get map_data_url(format: :geojson)
    lines = JSON.parse(response.body)["features"].select { |f| f.dig("properties", "kind") == "approach" }

    assert_equal 1, lines.size, "only routes with a path"
    assert_equal "LineString", lines.first.dig("geometry", "type")
    assert_equal({ "kind" => "approach", "areaName" => "A", "minutes" => 5, "transport" => "walking" }, lines.first["properties"])
  end

  test "a problem carries its boulder's page and how many problems that page lists" do
    @boulder_a.update!(name: "The Wave")
    on = 2.times.map { |i| create_problem("On #{i}", boulder: @boulder_a) }
    create_problem("Hidden", boulder: @boulder_a, hidden: true)
    @area_a.problems.create!(name: "No location", grade: "5", steepness: "wall", boulder: @boulder_a)
    off = create_problem("Off", location: FACTORY.point(-4.01, 50.49))

    get map_data_url(format: :geojson)
    props = JSON.parse(response.body)["features"].map { |f| f["properties"] }.index_by { |p| p["id"] }

    link = props[on.first.id]
    assert_equal "The Wave", link["onBoulder"]
    assert_equal "/dartmoor/map-data-a/boulders#boulder-#{@boulder_a.id}", link["boulderPath"]
    assert_equal 2, link["boulderProblemCount"]
    assert_nil link["boulderId"], "not `boulderId`, which marks an outline"
    %w[onBoulder boulderPath boulderProblemCount].each { |key| assert_not props[off.id].key?(key) }

    get area_boulders_url(@area_a)
    assert_select "details#boulder-#{@boulder_a.id}", text: /2 problems/
  end

  def create_problem(name, location: FACTORY.point(-3.9995, 50.5005), **attributes)
    @area_a.problems.create!(name: name, grade: "5", steepness: "wall", location: location, **attributes)
  end
end
