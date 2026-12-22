require "test_helper"

# The Locations tab: shown on an area's tool bar only while something looks wrong, and only
# for the admins of that area.
class Admin::LocationChecksTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "mine" ])

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
      define_method(:current_admin_user) { AREA_ADMIN }
    end
    @mine = Area.create!(name: "Mine", slug: "mine", published: true)
    @theirs = Area.create!(name: "Theirs", slug: "theirs", published: true)
    3.times { |i| @mine.problems.create!(name: "Near #{i}", steepness: "wall", lat: 50.6 + i * 0.0002, lon: -3.8) }
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  test "no tab while nothing looks wrong" do
    get admin_area_parking_path(area_slug: "mine")
    assert_select "#area-toolbar a", text: /Locations/, count: 0
    get admin_area_location_check_path(area_slug: "mine")
    assert_response :success
    assert_select "p", text: /Nothing looks out of place/
  end

  test "a stray problem shows a count on the tool bar and the areas list, and a fix link" do
    stray = @mine.problems.create!(name: "Hanging Fruit", steepness: "wall", lat: 50.636, lon: -3.8)
    get admin_area_parking_path(area_slug: "mine")
    assert_select "#area-toolbar a", text: /Locations\s*1/
    get admin_areas_path
    assert_select "a[href=?]", admin_area_location_check_path(area_slug: "mine"), text: /Locations\s*1/
    get admin_area_location_check_path(area_slug: "mine")
    assert_select "a[href=?]", edit_admin_problem_path(stray), text: "Fix position"
    assert_select "div", text: /4\.0 km from the rest of the crag/
  end

  test "an area admin can't open another crag's list" do
    get admin_area_location_check_path(area_slug: "theirs")
    assert_redirected_to admin_root_path
  end
end
