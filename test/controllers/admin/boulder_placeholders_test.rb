require "test_helper"

class Admin::BoulderPlaceholdersTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "mine" ])
  RING = [ [ -3.9, 50.6 ], [ -3.8999, 50.6 ], [ -3.8999, 50.6001 ], [ -3.9, 50.6001 ] ].freeze

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
      define_method(:current_admin_user) { AREA_ADMIN }
    end

    @mine = Area.create!(name: "Mine", slug: "mine", published: true)
    @outline = @mine.boulders.create!(name: "Drawn", polygon: polygon(RING))
    @pinned = @mine.boulders.create!(name: "Eyelid", location: FACTORY.point(-3.8990, 50.6010))
    @inside = @mine.boulders.create!(name: "Mega Wall", location: FACTORY.point(-3.89995, 50.60005))
    @no_pin = @mine.boulders.create!(name: "Somewhere")
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  def polygon(ring)
    FACTORY.polygon(FACTORY.linear_ring((ring + [ ring.first ]).map { |x, y| FACTORY.point(x, y) }))
  end

  def ring_of(boulder) = boulder.polygon.exterior_ring.points.map { |p| [ p.x, p.y ] }

  test "a placeholder outline goes at each pin, skipping pins inside an outline" do
    problem = @mine.problems.create!(name: "Blink", steepness: "wall", boulder: @pinned)

    post admin_area_boulder_placeholders_path(area_slug: "mine"), as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal [ "Eyelid" ], body["made"].map { |b| b["name"] }
    assert_equal [ { "id" => @inside.id, "name" => "Mega Wall", "inside" => "Drawn" } ], body["skipped"]

    @pinned.reload
    assert @pinned.placeholder
    assert_equal 9, @pinned.polygon.exterior_ring.num_points
    # About 3 m from the pin on every side, centred on it
    centre = Boulder.where(id: @pinned.id).pick(Arel.sql("ST_Distance(ST_Centroid(polygon::geometry)::geography, location)"))
    assert_operator centre, :<, 0.1
    edge = Boulder.where(id: @pinned.id).pick(Arel.sql("ST_Distance(ST_ExteriorRing(polygon::geometry)::geography, location)"))
    assert_in_delta 2.8, edge, 0.2
    assert_equal @pinned, problem.reload.boulder

    assert_not @inside.reload.placed?
    assert_not @no_pin.reload.placed?
    assert_not @outline.reload.placeholder
  end

  test "an area admin can't make placeholders in someone else's area" do
    Area.create!(name: "Theirs", slug: "theirs", published: true).boulders.create!(name: "X", location: FACTORY.point(-3.8, 50.6))

    post admin_area_boulder_placeholders_path(area_slug: "theirs"), as: :json

    assert_not Boulder.find_by(name: "X").placed?
  end

  test "reshaping a placeholder makes it a real outline; dragging it whole doesn't" do
    @pinned.place_at_pin!
    # As the ✥ handle does: the same shift on the web map's Mercator grid, here a long way
    # (about 1 km south), so the shift in latitude differs from corner to corner
    to_y = ->(lat) { Math.log(Math.tan(Math::PI / 4 + lat * Math::PI / 360)) }
    to_lat = ->(y) { (2 * Math.atan(Math.exp(y)) - Math::PI / 2) * 180 / Math::PI }
    moved = ring_of(@pinned).map { |x, y| [ x + 0.00002, to_lat.(to_y.(y) - 0.00025) ] }
    assert_operator (moved[2][1] - ring_of(@pinned)[2][1]) - (moved[6][1] - ring_of(@pinned)[6][1]), :>, 1e-9

    patch admin_boulder_path(@pinned), params: { coordinates: moved }, as: :json
    assert_response :success
    assert_equal true, response.parsed_body["placeholder"]
    assert @pinned.reload.placeholder

    reshaped = ring_of(@pinned)
    reshaped[2] = [ reshaped[2][0] + 0.00002, reshaped[2][1] ]
    patch admin_boulder_path(@pinned), params: { coordinates: reshaped }, as: :json
    assert_equal false, response.parsed_body["placeholder"]
    assert_not @pinned.reload.placeholder
  end

  test "two names on the same pin: the second is skipped as inside the first's placeholder" do
    @mine.boulders.create!(name: "Twin", location: @pinned.location)

    post admin_area_boulder_placeholders_path(area_slug: "mine"), as: :json

    assert_equal [ "Eyelid" ], response.parsed_body["made"].map { |b| b["name"] }
    assert_includes response.parsed_body["skipped"].map { |b| [ b["name"], b["inside"] ] }, [ "Twin", "Eyelid" ]
  end

  test "the editor's map data marks placeholders" do
    @pinned.place_at_pin!

    get admin_map_path(area_id: @mine.id, format: :geojson)

    by_name = JSON.parse(response.body)["features"].select { |f| f["geometry"]["type"] == "Polygon" }.
      to_h { |f| [ f["properties"]["name"], f["properties"]["placeholder"] ] }
    assert_equal({ "Drawn" => false, "Eyelid" => true }, by_name)
  end
end
