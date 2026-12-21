require "test_helper"

# The fields offline search (offline_areas.js searchOffline) and direct result links rely on.
class OfflineSearchDataTest < ActionDispatch::IntegrationTest
  setup do
    @area = Area.create!(name: "Quartzite Tor", slug: "quartzite-tor", published: true)
    @area.boulders.create!(polygon: FACTORY.polygon(FACTORY.linear_ring(
      [ [ -3.8, 50.5 ], [ -3.8, 50.501 ], [ -3.799, 50.501 ], [ -3.8, 50.5 ] ].map { |x, y| FACTORY.point(x, y) }
    )))
    @problem = @area.problems.create!(name: "Xylophone Crack", grade: "6a", steepness: "wall",
      location: RGeo::Geographic.spherical_factory(srid: 4326).point(-3.7995, 50.5005))
  end

  test "search results carry their page path" do
    get search_url(query: "Xylophone", locale: "en")
    problem = response.parsed_body.find { |r| r["type"] == "Problem" }
    assert_equal "/dartmoor/quartzite-tor/#{@problem.id}-xylophone-crack", problem["path"]

    get search_url(query: "Quartzite", locale: "en")
    area = response.parsed_body.find { |r| r["type"] == "Area" }
    assert_equal "/dartmoor/quartzite-tor", area["path"]
  end

  test "map data problems carry their area name" do
    get map_data_url(format: :geojson)
    feature = JSON.parse(response.body)["features"].find { |f| f.dig("properties", "id") == @problem.id }
    assert_equal "Quartzite Tor", feature.dig("properties", "areaName")
  end

  test "area labels carry the area page path" do
    get area_labels_url(format: :geojson)
    feature = JSON.parse(response.body)["features"].find { |f| f["id"] == @area.id }
    assert_equal "/dartmoor/quartzite-tor", feature.dig("properties", "path")
  end

  test "area labels carry crag groups, and grouped crags name their group" do
    group = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    @area.update!(cluster: group)
    other = Area.create!(name: "Shaptor", slug: "shaptor", published: true, cluster: group)
    other.problems.create!(name: "Shaptor Slab", steepness: "slab", lat: 50.52, lon: -3.78)

    get area_labels_url(format: :geojson)
    features = JSON.parse(response.body)["features"]

    crag = features.find { |f| f["id"] == @area.id }
    assert_equal group.id, crag.dig("properties", "groupId")

    point = features.find { |f| f["id"] == "group-#{group.id}" }
    assert_equal "group", point.dig("properties", "kind")
    assert_equal "Bovey Woods", point.dig("properties", "name")
    assert_equal "/dartmoor/bovey-woods", point.dig("properties", "path")
    assert_equal 2, point.dig("properties", "problemCount")
    assert_in_delta 50.5, point.dig("properties", "southWestLat"), 1e-6
    assert_in_delta 50.52, point.dig("properties", "northEastLat"), 1e-6
  end

  test "a crag not in a group has no groupId, and no group point without published crags" do
    Cluster.create!(name: "Empty", slug: "empty")
    get area_labels_url(format: :geojson)
    features = JSON.parse(response.body)["features"]

    assert_not features.find { |f| f["id"] == @area.id }["properties"].key?("groupId")
    assert_empty features.select { |f| f.dig("properties", "kind") == "group" }
  end
end
