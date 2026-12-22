require "test_helper"

class OldSlugsTest < ActionDispatch::IntegrationTest
  setup do
    @area = Area.create!(name: "Hound Tor", slug: "houndtor", published: true)
    @area.update!(slug: "hound-tor")
  end

  test "every public page of a renamed crag redirects, keeping the rest of the address" do
    {
      "/dartmoor/houndtor" => "/dartmoor/hound-tor",
      "/dartmoor/houndtor/problems?a=1&b=2" => "/dartmoor/hound-tor/problems?a=1&b=2",
      "/dartmoor/houndtor/boulders" => "/dartmoor/hound-tor/boulders",
      "/dartmoor/houndtor/print" => "/dartmoor/hound-tor/print",
      "/dartmoor/houndtor/map" => "/dartmoor/hound-tor/map",
      "/dartmoor/houndtor/offline-data?sw-bypass=9" => "/dartmoor/hound-tor/offline-data?sw-bypass=9",
      "/dartmoor/houndtor/12-houndtor-arete" => "/dartmoor/hound-tor/12-houndtor-arete",
      "/map/houndtor?pid=12" => "/map/hound-tor?pid=12",
      "/mapping/map/houndtor" => "/mapping/map/hound-tor"
    }.each do |old, new|
      get old
      assert_response :moved_permanently, old
      assert_equal "http://www.example.com#{new}", response.location
    end
    assert_match "max-age=3600", response.headers["Cache-Control"]

    get "/dartmoor/hound-tor"
    assert_response :success
  end

  test "an unpublished crag's old address is a plain 404" do
    @area.update!(published: false)

    get "/dartmoor/houndtor"
    assert_response :not_found
    assert_nil response.location
  end

  test "a renamed group redirects while it has a published crag" do
    group = Cluster.create!(name: "Haytor Down", slug: "haytor-dowwm")
    group.update!(slug: "haytor-down")
    get "/dartmoor/haytor-dowwm"
    assert_response :not_found

    @area.update!(cluster: group)
    get "/dartmoor/haytor-dowwm"
    assert_redirected_to "/dartmoor/haytor-down"
    get "/map/haytor-dowwm"
    assert_redirected_to "/map/haytor-down"
  end

  test "renamed twice goes straight to the latest; renamed back doesn't loop" do
    @area.update!(slug: "hound-tor-rocks")
    get "/dartmoor/houndtor"
    assert_redirected_to "/dartmoor/hound-tor-rocks"

    @area.update!(slug: "houndtor")
    get "/dartmoor/houndtor"
    assert_response :success
    get "/dartmoor/hound-tor"
    assert_redirected_to "/dartmoor/houndtor"
  end

  test "a new crag can take an old address, but isn't given one automatically" do
    assert_equal "houndtor-2", Area.unique_slug_for("Houndtor")

    Area.create!(name: "Other", slug: "houndtor", published: true)
    get "/dartmoor/houndtor"
    assert_response :success
    assert_select "h1", /Other/
  end

  test "area admins keep their access after a rename" do
    account = AdminAccount.create!(username: "sam", password: "long enough password", role: "area_admin", area_slugs: %w[hound-tor])
    @area.update!(slug: "hound-tor-rocks")

    assert_equal %w[hound-tor-rocks], account.reload.area_slugs
  end

  test "deleting a crag forgets its old addresses" do
    @area.destroy!
    assert_empty OldSlug.all
  end
end
