require "test_helper"

class Admin::BoulderRocksTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "mine" ])
  METRE = 1 / 111_320.0 # of latitude, in degrees

  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
      define_method(:current_admin_user) { AREA_ADMIN }
    end

    @mine = Area.create!(name: "Mine", slug: "mine", published: true)
    # Three 5 m faces, 0.2 m apart, then one 3 m further on
    @wave, @slab, @trench = [ [ "The Wave", 0 ], [ "Slab", 5.2 ], [ "Trench", 10.4 ] ].map { |name, south| face(name, south) }
    @apart = face("Apart", 18.4)
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  test "ticked outlines become one rock, and unticking one takes it off" do
    join @wave, @slab, @trench
    assert_response :success
    assert_equal [ @wave, @slab, @trench ].map { |b| b.id.to_s }.sort, response.parsed_body["rocks"].keys.sort
    assert_equal 1, rock_ids(@wave, @slab, @trench).uniq.size
    assert_nil @apart.reload.rock_id

    join @wave, @slab
    assert_nil @trench.reload.rock_id
    assert_equal 1, rock_ids(@wave, @slab).compact.uniq.size

    join @wave
    assert_equal [ nil, nil ], rock_ids(@wave, @slab), "one face on its own isn't a rock"
  end

  test "ticking a face of another rock joins the two rocks" do
    join @wave, @slab
    join @trench, @apart
    join @wave, @slab, @trench
    assert_equal 1, rock_ids(@wave, @slab, @trench, @apart).compact.uniq.size
    assert_equal 4, rock_ids(@wave, @slab, @trench, @apart).compact.size
  end

  test "outlines elsewhere, names not drawn yet and other people's areas are refused" do
    other = Area.create!(name: "Other", slug: "other", published: true)
    elsewhere = face("Elsewhere", 0, area: other)
    join @wave, elsewhere
    assert_response :unprocessable_entity

    join @wave, @mine.boulders.create!(name: "Not drawn")
    assert_response :unprocessable_entity
    assert_nil @wave.reload.rock_id

    join elsewhere, elsewhere
    assert_not_equal 200, response.status
  end

  test "the public map gets one closed-up shape, with the faces kept for their names" do
    join @wave, @slab, @trench
    shapes, faces = map_shapes
    assert_equal 1, shapes.size
    assert_equal({ "kind" => "rock" }, shapes.first["properties"])
    assert_equal 1, shapes.first.dig("geometry", "coordinates").size, "no holes where the gaps were"
    lats = shapes.first.dig("geometry", "coordinates", 0).map(&:last)
    assert_in_delta 15.4, (lats.max - lats.min) / METRE, 0.1, "the outside hasn't grown"
    assert_equal [ "Slab", "The Wave", "Trench" ], faces.select { |p| p["rockId"] }.map { |p| p["boulderName"] }.sort
    assert_not faces.find { |p| p["boulderName"] == "Apart" }.key?("rockId")
  end

  test "faces too far apart to close up stay separate shapes" do
    join @trench, @apart
    assert_equal 2, map_shapes.first.size
  end

  test "a hidden face is left out, and a rock with one face showing is an ordinary boulder" do
    join @wave, @slab
    @slab.update!(hidden: true)
    shapes, faces = map_shapes
    assert_empty shapes
    assert faces.none? { |p| p.key?("rockId") }
  end

  test "losing its outline takes a boulder off its rock" do
    join @wave, @slab
    @wave.reload.remove_outline!
    assert_nil @wave.reload.rock_id
  end

  private

  def face(name, south, area: @mine)
    lat = 50.6 + south * METRE
    ring = [ [ -3.9, lat ], [ -3.8999, lat ], [ -3.8999, lat + 5 * METRE ], [ -3.9, lat + 5 * METRE ], [ -3.9, lat ] ]
    area.boulders.create!(name: name, polygon: FACTORY.polygon(FACTORY.linear_ring(ring.map { |x, y| FACTORY.point(x, y) })))
  end

  def join(boulder, *others)
    patch rock_admin_boulder_path(boulder), params: { with: others.map(&:id) }, as: :json
  end

  def rock_ids(*boulders) = boulders.map { |boulder| boulder.reload.rock_id }

  def map_shapes
    get map_data_url(format: :geojson, area_id: @mine.id)
    shapes, faces = JSON.parse(response.body)["features"].partition { |f| f.dig("properties", "kind") == "rock" }
    [ shapes, faces.map { |f| f["properties"] } ]
  end
end
