require "test_helper"

class PoiRouteTest < ActiveSupport::TestCase
  setup do
    @area = Area.create!(name: "Crag", slug: "poi-route-crag", published: true)
    @area.boulders.create!(polygon: FACTORY.polygon(FACTORY.linear_ring([
      FACTORY.point(-3.7, 50.6), FACTORY.point(-3.7, 50.601), FACTORY.point(-3.699, 50.601), FACTORY.point(-3.7, 50.6)
    ])))
    @parking = Poi.create!(name: "Lay-by", location: FACTORY.point(-3.71, 50.6))
    @route = PoiRoute.new(area: @area, poi: @parking, transport: "walking", distance: 999)
  end

  test "a path sets the distance to its length" do
    @route.path_json = [ [ -3.71, 50.6 ], [ -3.70, 50.6 ] ].to_json
    assert @route.save, @route.errors.full_messages.to_sentence
    assert_in_delta 707, @route.distance, 2
    assert_equal [ [ -3.71, 50.6 ], [ -3.7, 50.6 ] ], JSON.parse(@route.path_json)
  end

  test "a blank path clears it and keeps the typed distance" do
    @route.update!(path_json: [ [ -3.71, 50.6 ], [ -3.70, 50.6 ] ].to_json)
    @route.update!(path_json: "", distance: 500)
    assert_nil @route.path
    assert_equal 500, @route.distance
  end

  test "unreadable, single-point, off-the-map or far-away paths are refused" do
    {
      "nonsense" => /couldn't be read/,
      [ [ "a", 1 ], [ 2, 3 ] ].to_json => /couldn't be read/,
      [ [ -3.71, 50.6 ] ].to_json => /at least 2 points/,
      [ [ -3.71, 50.6 ], [ 200, 50.6 ] ].to_json => /off the map/,
      [ [ -3.71, 50.6 ], [ -3.5, 50.6 ] ].to_json => /more than 5 km from the crag/
    }.each do |json, message|
      route = PoiRoute.new(area: @area, poi: @parking, transport: "walking", distance: 100, path_json: json)
      assert_not route.valid?, json
      assert_match message, route.errors[:path].to_sentence, json
    end
  end

  test "too many points are refused" do
    @route.path_json = Array.new(PoiRoute::MAX_PATH_POINTS + 1) { |i| [ -3.71 + i * 0.00001, 50.6 ] }.to_json
    assert_not @route.valid?
  end

  test "a crag with no outlines yet takes any sensible path" do
    bare = Area.create!(name: "Bare", slug: "poi-route-bare")
    route = PoiRoute.new(area: bare, poi: @parking, transport: "walking", path_json: [ [ -3.71, 50.6 ], [ -3.5, 50.6 ] ].to_json)
    assert route.valid?, route.errors.full_messages.to_sentence
  end

  test "warns when the path starts away from the parking (drawn backwards)" do
    @route.path_json = [ [ -3.71, 50.6 ], [ -3.70, 50.6 ] ].to_json
    assert_not @route.starts_far_from_parking?
    @route.path_json = [ [ -3.70, 50.6 ], [ -3.71, 50.6 ] ].to_json
    assert @route.starts_far_from_parking?
  end

  test "with no distance and no path, it's the straight line to the nearest boulder" do
    route = PoiRoute.create!(area: @area, poi: @parking, transport: "walking")
    assert_in_delta 707, route.distance, 5, "parking is 0.01 degrees of longitude west of the outline"
  end

  test "a typed distance or a path wins over the straight line" do
    assert_equal 999, PoiRoute.create!(area: @area, poi: @parking, transport: "walking", distance: 999).distance
  end

  test "a crag with no outlines measures to its middle, and none at all stays invalid" do
    bare = Area.create!(name: "Bare", slug: "poi-route-bare-2")
    route = PoiRoute.new(area: bare, poi: @parking, transport: "walking")
    assert_not route.valid?, "no outlines, no bounds: nothing to measure to"
    assert route.errors[:distance].any?
  end
end
