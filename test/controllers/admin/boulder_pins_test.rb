require "test_helper"

class Admin::BoulderPinsTest < ActionDispatch::IntegrationTest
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
    @outline = @mine.boulders.create!(name: "Drawn", polygon: FACTORY.polygon(FACTORY.linear_ring((RING + [ RING.first ]).map { |x, y| FACTORY.point(x, y) })))
    @listed = @mine.boulders.create!(name: "Eyelid")
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  test "a pasted position pins a listed boulder, and its problems are estimated round it" do
    problem = @mine.problems.create!(name: "Blink", steepness: "wall", boulder: @listed)

    patch pin_admin_boulder_path(@listed), params: { at: "50.6005, -3.8995" }, as: :json

    assert_response :success
    assert_in_delta 50.6005, response.parsed_body["lat"]
    @listed.reload
    assert_in_delta(-3.8995, @listed.location.lon)
    assert problem.reload.location_estimated
    assert_equal "Eyelid", @listed.audits.last.auditable.name
    assert_equal [ "location" ], @listed.audits.last.audited_changes.keys
  end

  test "moving a pin (a drag) takes the estimated problems with it; blank removes it" do
    @listed.update!(location: FACTORY.point(-3.8995, 50.6005))
    problem = @mine.problems.create!(name: "Blink", steepness: "wall", boulder: @listed)
    @listed.estimate_location!(problem)
    before = problem.reload.location
    # Estimated from a photo taken 100 m away: not from the pin, so it stays
    from_photo = @mine.problems.create!(name: "Far", steepness: "wall", boulder: @listed,
                                        location: FACTORY.point(-3.8995, 50.6014), location_estimated: true)

    patch pin_admin_boulder_path(@listed), params: { lat: 50.6006, lon: -3.8996 }, as: :json
    assert_response :success
    after = problem.reload.location
    assert_in_delta before.lat + 0.0001, after.lat, 1e-9
    assert_in_delta before.lon - 0.0001, after.lon, 1e-9
    assert problem.location_estimated
    assert_in_delta 50.6014, from_photo.reload.location.lat, 1e-9

    patch pin_admin_boulder_path(@listed), params: { lat: "", lon: "" }, as: :json
    assert_response :success
    assert_nil @listed.reload.location
  end

  test "refuses a drawn boulder, an unreadable position and one far from the crag" do
    patch pin_admin_boulder_path(@outline), params: { at: "50.6005, -3.8995" }, as: :json
    assert_response :unprocessable_entity
    assert_match "already drawn", response.parsed_body["error"]

    patch pin_admin_boulder_path(@listed), params: { at: "somewhere" }, as: :json
    assert_response :unprocessable_entity

    patch pin_admin_boulder_path(@listed), params: { at: "50.70, -3.8995" }, as: :json
    assert_response :unprocessable_entity
    assert_match "km from Mine", response.parsed_body["error"]
    assert_nil @listed.reload.location
  end

  test "an area admin can't pin a boulder in someone else's area" do
    theirs = Area.create!(name: "Theirs", slug: "theirs", published: true).boulders.create!(name: "X")

    patch pin_admin_boulder_path(theirs), params: { at: "50.6005, -3.8995" }, as: :json

    assert_nil theirs.reload.location
  end

  test "adds a boulder name, with or without a pin, but not one already there" do
    post admin_area_listed_boulders_path(area_slug: "mine"), params: { name: "Mega wall", at: "50.6004 -3.8994" }, as: :json
    assert_response :success
    added = @mine.boulders.find_by(name: "Mega wall")
    assert_not added.placed?
    assert_in_delta 50.6004, added.location.lat

    post admin_area_listed_boulders_path(area_slug: "mine"), params: { name: "Bear hunt", at: "" }, as: :json
    assert_response :success
    assert_nil @mine.boulders.find_by(name: "Bear hunt").location

    post admin_area_listed_boulders_path(area_slug: "mine"), params: { name: "eyelid" }, as: :json
    assert_response :unprocessable_entity
    assert_match "already on the list", response.parsed_body["error"]

    # A bad position adds nothing
    post admin_area_listed_boulders_path(area_slug: "mine"), params: { name: "Matinee", at: "51.5, -0.1" }, as: :json
    assert_response :unprocessable_entity
    assert_nil @mine.boulders.find_by(name: "Matinee")
  end

  test "the first pin at a crag with nothing mapped goes anywhere" do
    empty = Area.create!(name: "New Crag", slug: "mine-2", published: false)
    boulder = empty.boulders.create!(name: "Only")

    assert boulder.pin_at!(50.1, -5.0)
    assert_in_delta 50.1, boulder.reload.location.lat
  end
end
