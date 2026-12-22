require "test_helper"

class Admin::AreasControllerTest < ActionDispatch::IntegrationTest
  SUPER_ADMIN = AdminUser.new(username: "local", role: "super_admin", areas: [])

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
    end
    Admin::BaseController.define_method(:current_admin_user) { SUPER_ADMIN }
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  test "a bad slug is refused with the reason, and the form keeps what was typed" do
    assert_no_difference -> { Area.count } do
      post admin_areas_path, params: { area: { name: "Hound Tor", slug: "Hound Tor!" } }
    end
    assert_response :unprocessable_entity
    assert_match "lower-case letters", response.body
    assert_select "input[name='area[slug]'][value='Hound Tor!']"
  end

  test "after a refused rename the form still posts to the saved address" do
    Area.create!(name: "Hound Tor", slug: "hound-tor")

    [ "Hound Tor!", "" ].each do |slug|
      patch admin_area_path("hound-tor"), params: { area: { slug: slug } }
      assert_response :unprocessable_entity
      assert_select "form[action='#{admin_area_path("hound-tor")}']"
    end
  end
end
