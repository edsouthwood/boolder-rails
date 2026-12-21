require "test_helper"

# The Parking tab: area admins add and change their own crags' parking, but can't move a
# spot that also serves a crag they don't look after.
class Admin::AreaParkingTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "mine" ])
  SUPER_ADMIN = AdminUser.new(username: "boss", role: "super_admin")

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
    end
    sign_in_as AREA_ADMIN

    @mine = Area.create!(name: "Mine", slug: "mine", published: true)
    @theirs = Area.create!(name: "Theirs", slug: "theirs", published: true)
    @mine.boulders.create!(polygon: FACTORY.polygon(FACTORY.linear_ring([
      FACTORY.point(-3.7, 50.6), FACTORY.point(-3.7, 50.601), FACTORY.point(-3.699, 50.601), FACTORY.point(-3.7, 50.6)
    ])))
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  def sign_in_as(user)
    Admin::BaseController.define_method(:current_admin_user) { user }
  end

  def new_spot_params(name: "Lay-by")
    { poi: { name: name, location_lat: "50.598", location_lon: "-3.705" }, poi_route: { distance: "350", transport: "walking" } }
  end

  test "area admin adds a new parking spot to their crag" do
    get admin_area_parking_path(area_slug: "mine")
    assert_response :success
    assert_select "#area-toolbar a[aria-current=page]", text: /Parking/

    assert_difference -> { Poi.count } => 1, -> { PoiRoute.count } => 1 do
      post admin_area_parking_path(area_slug: "mine"), params: new_spot_params
    end
    assert_redirected_to admin_area_parking_path(area_slug: "mine")
    route = @mine.poi_routes.sole
    assert_equal [ "Lay-by", "parking", 350 ], [ route.poi.name, route.poi.poi_type, route.distance ]
    assert_in_delta 50.598, route.poi.location.lat, 1e-6
  end

  test "area admin picks parking that's already nearby" do
    spot = Poi.create!(name: "Shared", poi_type: "parking", location: FACTORY.point(-3.701, 50.6))
    get admin_area_new_parking_path(area_slug: "mine")
    assert_select "input[type=radio][name=poi_id][value='#{spot.id}']"

    assert_no_difference -> { Poi.count } do
      post admin_area_parking_path(area_slug: "mine"), params: new_spot_params.merge(poi_id: spot.id)
    end
    assert_equal spot, @mine.poi_routes.sole.poi
  end

  test "a missing location is shown back, saving nothing" do
    assert_no_difference -> { Poi.count } do
      post admin_area_parking_path(area_slug: "mine"),
        params: { poi: { name: "No place" }, poi_route: { distance: "100", transport: "walking" } }
    end
    assert_response :unprocessable_entity
  end

  test "area admin can't touch another crag's parking" do
    get admin_area_parking_path(area_slug: "theirs")
    assert_redirected_to admin_root_path

    assert_no_difference -> { PoiRoute.count } do
      post admin_area_parking_path(area_slug: "theirs"), params: new_spot_params
    end
    assert_redirected_to admin_root_path

    route = PoiRoute.create!(area: @theirs, poi: Poi.create!(name: "Theirs", location: FACTORY.point(-3.7, 50.6)), distance: 100, transport: "walking")
    delete admin_area_parking_route_path(area_slug: "mine", id: route.id)
    assert_response :not_found
    assert PoiRoute.exists?(route.id)
  end

  test "a spot shared with someone else's crag can't be moved or renamed by an area admin" do
    spot = Poi.create!(name: "Shared", poi_type: "parking", location: FACTORY.point(-3.701, 50.6))
    route = PoiRoute.create!(area: @mine, poi: spot, distance: 100, transport: "walking")
    PoiRoute.create!(area: @theirs, poi: spot, distance: 900, transport: "walking")

    get admin_area_edit_parking_path(area_slug: "mine", id: route.id)
    assert_select "input[name='poi[name]'][disabled]"

    patch admin_area_parking_route_path(area_slug: "mine", id: route.id),
      params: { poi: { name: "Renamed", location_lat: "51", location_lon: "-3" }, poi_route: { distance: "150", transport: "walking" } }
    assert_redirected_to admin_area_parking_path(area_slug: "mine")
    assert_equal 150, route.reload.distance, "their own walk can still change"
    assert_equal "Shared", spot.reload.name
    assert_in_delta 50.6, spot.location.lat, 1e-6

    sign_in_as SUPER_ADMIN
    patch admin_area_parking_route_path(area_slug: "mine", id: route.id),
      params: { poi: { name: "Renamed" }, poi_route: { distance: "150", transport: "walking" } }
    assert_equal "Renamed", spot.reload.name
  end

  test "removing parking from a crag keeps the spot for other crags" do
    spot = Poi.create!(name: "Shared", poi_type: "parking", location: FACTORY.point(-3.701, 50.6))
    route = PoiRoute.create!(area: @mine, poi: spot, distance: 100, transport: "walking")

    delete admin_area_parking_route_path(area_slug: "mine", id: route.id)
    assert_redirected_to admin_area_parking_path(area_slug: "mine")
    assert_not PoiRoute.exists?(route.id)
    assert Poi.exists?(spot.id)
  end

  test "the same spot can't be listed twice for one crag" do
    spot = Poi.create!(name: "Shared", poi_type: "parking", location: FACTORY.point(-3.701, 50.6))
    PoiRoute.create!(area: @mine, poi: spot, distance: 100, transport: "walking")
    assert_no_difference -> { PoiRoute.count } do
      post admin_area_parking_path(area_slug: "mine"), params: new_spot_params.merge(poi_id: spot.id)
    end
    assert_response :unprocessable_entity
  end

  test "an approach path is saved with the parking, and sets the distance" do
    post admin_area_parking_path(area_slug: "mine"),
      params: new_spot_params.deep_merge(poi_route: { distance: "", path_json: [ [ -3.705, 50.598 ], [ -3.7, 50.6 ] ].to_json })
    assert_redirected_to admin_area_parking_path(area_slug: "mine")
    route = @mine.poi_routes.sole
    assert_equal 2, route.path.num_points
    assert_in_delta 418, route.distance, 5

    get admin_area_edit_parking_path(area_slug: "mine", id: route.id)
    assert_select "input[name='poi_route[path_json]'][value=?]", route.path_json
    assert_select "[data-controller=approach-editor]"

    patch admin_area_parking_route_path(area_slug: "mine", id: route.id), params: { poi_route: { distance: "250", transport: "walking", path_json: "" } }
    assert_nil route.reload.path
    assert_equal 250, route.distance
  end

  test "a path that goes miles off is refused and shown back" do
    post admin_area_parking_path(area_slug: "mine"),
      params: new_spot_params.deep_merge(poi_route: { path_json: [ [ -3.705, 50.598 ], [ -3.0, 50.6 ] ].to_json })
    assert_response :unprocessable_entity
    assert_match "5 km", flash[:error]
    assert_equal 0, @mine.poi_routes.count
  end

  test "picking nearby parking without a distance measures it, and the map offers the nearby spots" do
    spot = Poi.create!(name: "Shared", poi_type: "parking", location: FACTORY.point(-3.701, 50.6))
    get admin_area_new_parking_path(area_slug: "mine")
    assert_select "form[data-approach-editor-nearby-value*=?]", "\"name\":\"Shared\""
    assert_select "input[name='poi_route[distance]'][required]", count: 0

    post admin_area_parking_path(area_slug: "mine"), params: { poi_id: spot.id, poi: { name: "" }, poi_route: { distance: "", transport: "walking" } }
    assert_redirected_to admin_area_parking_path(area_slug: "mine")
    assert_in_delta 71, @mine.poi_routes.sole.distance, 3
  end
end
