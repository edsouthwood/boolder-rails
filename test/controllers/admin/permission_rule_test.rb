require "test_helper"

# CLAUDE.md's rule, checked on every run: area admins may only touch their own areas, so
# every admin controller must check access (require_area_access, require_super_admin, or a
# query scoped to the signed-in account), or be listed below with the reason it needn't.
class Admin::PermissionRuleTest < ActiveSupport::TestCase
  GUARDS = /
    require_area_access | require_super_admin |
    \w+_by\(current_admin_user\) | current_admin_user\.(?:can_access_area\?|accessible_area_slugs|super_admin\?)
  /x

  # Controllers that are fine for any signed-in admin, and why. Keep the reasons honest:
  # a controller that starts changing area data comes off this list and gets a guard.
  EXEMPT = {
    "base_controller.rb" => "defines the guards",
    "docs_controller.rb" => "shows the in-app admin guide; reads nothing from the database",
    "mapping_controller.rb" => "read-only progress dashboard over published areas",
    "profiles_controller.rb" => "each admin changes only their own password",
    "redirects_controller.rb" => "only redirects to other admin pages, which check access themselves",
    "sessions_controller.rb" => "the login page itself"
  }.freeze

  test "every admin controller checks access, or says why it needn't" do
    unguarded = controller_files.reject { |name, source| EXEMPT.key?(name) || source.match?(GUARDS) }.keys
    assert_empty unguarded,
      "Guard writes with require_area_access / require_super_admin (Admin::BaseController), " \
      "or add the controller to EXEMPT in this test with the reason it needs no check"
  end

  test "every exempt controller still exists and still has no guard" do
    stale = EXEMPT.keys - [ "base_controller.rb" ] - controller_files.reject { |_, source| source.match?(GUARDS) }.keys
    assert_empty stale, "Remove these from EXEMPT: they are gone or now check access themselves"
  end

  private

  def controller_files
    @controller_files ||= Dir[Rails.root.join("app/controllers/admin/*_controller.rb")].to_h do |path|
      [ File.basename(path), File.read(path) ]
    end
  end
end
