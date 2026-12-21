require "test_helper"

class ClusterTest < ActiveSupport::TestCase
  test "slug must be a tidy address that no crag or other page uses" do
    Area.create!(name: "Shaptor", slug: "shaptor")

    assert Cluster.new(name: "Bovey Woods", slug: " Bovey-Woods ").tap(&:validate).errors[:slug].empty?
    assert_includes Cluster.new(name: "X", slug: "bovey woods").tap(&:validate).errors[:slug].join, "lower-case"
    assert_includes Cluster.new(name: "X", slug: "shaptor").tap(&:validate).errors[:slug].join, "crag"
    assert_includes Cluster.new(name: "X", slug: "levels").tap(&:validate).errors[:slug].join, "another page"
  end

  test "a crag can't take a group's address, and new crag slugs step round groups" do
    Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")

    area = Area.new(name: "Bovey Woods", slug: "bovey-woods")
    assert_includes area.tap(&:validate).errors[:slug].join, "crag group"
    assert_equal "bovey-woods-2", Area.unique_slug_for("Bovey Woods")
  end

  test "visible only once one of its crags is published; crags listed by name" do
    group = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    stonelands = Area.create!(name: "Stonelands", slug: "stonelands", cluster: group)
    assert_not group.visible?
    assert_empty Cluster.visible

    stonelands.update!(published: true)
    Area.create!(name: "Bearacleave", slug: "bearacleave", cluster: group, published: true)
    assert group.visible?
    assert_equal [ group ], Cluster.visible.to_a
    assert_equal %w[Bearacleave Stonelands], group.published_areas.map(&:name)
    assert_equal %w[Stonelands], Area.find_by(slug: "bearacleave").group_siblings.map(&:name)
  end

  test "bounds cover every published crag that has something mapped" do
    group = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    assert_nil group.serialized_bounds

    a = Area.create!(name: "A", slug: "a", cluster: group, published: true)
    b = Area.create!(name: "B", slug: "b", cluster: group, published: true)
    a.problems.create!(steepness: "wall", lat: 50.60, lon: -3.70)
    b.problems.create!(steepness: "wall", lat: 50.62, lon: -3.66)

    bounds = group.serialized_bounds
    assert_in_delta 50.60, bounds[:south_west][:lat], 1e-6
    assert_in_delta(-3.70, bounds[:south_west][:lng], 1e-6)
    assert_in_delta 50.62, bounds[:north_east][:lat], 1e-6
    assert_in_delta(-3.66, bounds[:north_east][:lng], 1e-6)
  end

  test "deleting a group keeps its crags" do
    group = Cluster.create!(name: "Bovey Woods", slug: "bovey-woods")
    area = Area.create!(name: "Shaptor", slug: "shaptor", cluster: group)
    group.destroy!
    assert_nil area.reload.cluster_id
  end
end
