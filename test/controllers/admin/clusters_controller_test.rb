require "test_helper"

# Crag groups in admin: super admins make them and choose their crags; area admins can't,
# not even by putting their own crag in a group from its edit form
class Admin::ClustersControllerTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "shaptor" ])
  SUPER_ADMIN = AdminUser.new(username: "boss", role: "super_admin")

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
    end
    sign_in_as SUPER_ADMIN

    @shaptor = Area.create!(name: "Shaptor", slug: "shaptor", published: true)
    @bearacleave = Area.create!(name: "Bearacleave", slug: "bearacleave", published: true)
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

  test "super admin creates a group with its crags" do
    get new_admin_cluster_url
    assert_response :success

    post admin_clusters_url, params: { cluster: { name: "Bovey Woods", slug: "bovey-woods", description: "Woods", area_ids: [ "", @shaptor.id, @bearacleave.id ] } }

    group = Cluster.find_by!(slug: "bovey-woods")
    assert_redirected_to admin_clusters_url
    assert_equal [ @bearacleave, @shaptor ].sort_by(&:id), group.areas.order(:id).to_a

    get admin_clusters_url
    assert_select "td", text: /Bearacleave, Shaptor/
  end

  test "unticking a crag takes it out; ticking one from another group moves it" do
    woods = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    other = Cluster.create!(name: "Other", slug: "other")
    @shaptor.update!(cluster: woods)
    @bearacleave.update!(cluster: other)

    patch admin_cluster_url(woods), params: { cluster: { name: "Bovey Woods", slug: "bovey-woods", area_ids: [ "", @bearacleave.id ] } }

    assert_nil @shaptor.reload.cluster_id
    assert_equal woods, @bearacleave.reload.cluster
  end

  test "a bad address is refused, nothing changes, and the form still posts to the group" do
    woods = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")

    patch admin_cluster_url(woods), params: { cluster: { name: "Bovey Woods", slug: "shaptor", area_ids: [ "", @shaptor.id ] } }

    assert_response :unprocessable_entity
    assert_select "form[action=?]", "/admin/groups/bovey-woods"
    assert_equal "bovey-woods", woods.reload.slug
    assert_nil @shaptor.reload.cluster_id
  end

  test "deleting a group keeps its crags" do
    woods = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    @shaptor.update!(cluster: woods)

    delete admin_cluster_url(woods)

    assert_redirected_to admin_clusters_url
    assert_not Cluster.exists?(woods.id)
    assert Area.exists?(@shaptor.id)
  end

  test "super admin picks a crag's group on its form" do
    woods = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    get edit_admin_area_url(@shaptor)
    assert_select "select[name=?]", "area[cluster_id]"

    patch admin_area_url(@shaptor), params: { area: { name: "Shaptor", cluster_id: woods.id } }
    assert_equal woods, @shaptor.reload.cluster
  end

  test "area admin can't manage groups or put their crag in one" do
    woods = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    sign_in_as AREA_ADMIN

    get admin_clusters_url
    assert_redirected_to admin_root_url
    assert_no_difference "Cluster.count" do
      post admin_clusters_url, params: { cluster: { name: "Mine", slug: "mine" } }
    end

    get edit_admin_area_url(@shaptor)
    assert_select "select[name=?]", "area[cluster_id]", count: 0
    patch admin_area_url(@shaptor), params: { area: { name: "Shaptor", cluster_id: woods.id } }
    assert_nil @shaptor.reload.cluster_id
  end
end
