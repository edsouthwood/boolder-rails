require "test_helper"

# Crag groups on the public site: the group page, the grouped crags list, the crag page,
# the map, search and the sitemap
class CragGroupsTest < ActionDispatch::IntegrationTest
  setup do
    @group = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods", description: "Wooded crags.\n\nPark carefully.")
    @shaptor = Area.create!(name: "Shaptor", slug: "shaptor", published: true, cluster: @group)
    @bearacleave = Area.create!(name: "Bearacleave", slug: "bearacleave", published: true, cluster: @group)
    @hound = Area.create!(name: "Hound Tor", slug: "hound-tor", published: true)
    @shaptor.problems.create!(name: "Shaptor Slab", steepness: "slab", lat: 50.60, lon: -3.70)
    @bearacleave.problems.create!(name: "Cleave Crack", steepness: "wall", lat: 50.62, lon: -3.66)
  end

  test "group page lists its published crags with their parking" do
    Area.create!(name: "Stonelands", slug: "stonelands", published: false, cluster: @group)
    parking = Poi.create!(name: "Shaptor lay-by", short_name: "Lay-by", poi_type: "parking", location: FACTORY.point(-3.69, 50.60))
    PoiRoute.create!(area: @shaptor, poi: parking, distance: 800, transport: "walking")

    get "/dartmoor/bovey-woods"

    assert_response :success
    assert_select "h1", "Bovey Woods"
    assert_select "h2", text: "Bearacleave"
    assert_select "h2", text: "Shaptor"
    assert_select "h2", text: "Stonelands", count: 0
    assert_select "li", text: /Lay-by.*walk 10 min/m
    assert_select "a[href=?]", "/map/bovey-woods"
    assert_select "p", text: "Park carefully."
  end

  test "group page is a 404 until a crag in it is published, and other slugs still reach crags" do
    @shaptor.update!(published: false)
    @bearacleave.update!(published: false)
    get "/dartmoor/bovey-woods"
    assert_response :not_found

    get "/dartmoor/hound-tor"
    assert_response :success
  end

  test "crags list shows the group in its place with its crags under it" do
    get "/dartmoor"

    assert_response :success
    names = css_select("ul[role=list] > li > a p:first-child, ul[role=list] > li > ul li a p").map { |p| p.text.squish }
    assert_equal [ "Bovey Woods 2 crags", "Bearacleave", "Shaptor", "Hound Tor" ], names
    assert_select "a[href=?]", "/dartmoor/bovey-woods"
  end

  test "crag page says which group it's in and links the others" do
    get "/dartmoor/shaptor"

    assert_response :success
    assert_select "p", text: /Part of\s+Bovey Woods/
    assert_select "h2", text: "Also in Bovey Woods"
    assert_select "a[href=?]", "/dartmoor/bearacleave"
    assert_includes response.body, '"name":"Bovey Woods"'

    get "/dartmoor/hound-tor"
    assert_no_match "Part of", response.body
  end

  test "map opens around the whole group, allowed to zoom out further" do
    get "/map/bovey-woods"

    assert_response :success
    bounds = JSON.parse(css_select("[data-mapbox-bounds-value]").first["data-mapbox-bounds-value"])
    assert_equal 12, bounds["minZoom"]
    assert_in_delta 50.60, bounds["southWestLat"], 1e-6
    assert_in_delta 50.62, bounds["northEastLat"], 1e-6
  end

  test "search finds the group, shaped like an area that opens its page" do
    get "/search", params: { query: "bovey" }

    group = response.parsed_body.find { |r| r["kind"] == "group" }
    assert_equal "Bovey Woods", group["name"]
    assert_equal "/dartmoor/bovey-woods", group["path"]
    assert_equal "Area", group["type"]
    assert_equal 12, group["min_zoom"]
  end

  test "sitemap lists visible groups" do
    get "/sitemap.xml"
    assert_includes response.body, "/dartmoor/bovey-woods"
  end
end
