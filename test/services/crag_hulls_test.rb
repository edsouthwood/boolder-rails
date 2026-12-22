require "test_helper"

class CragHullsTest < ActiveSupport::TestCase
  LAT = 50.6
  LON = -3.8

  setup do
    @area = Area.create!(name: "Hull Tor", slug: "hull-tor", published: true)
  end

  # A square boulder about 15 m across, `east` metres east of LON
  def boulder_at(east, **attrs)
    lon = LON + east / 70_700.0
    d = 0.0001
    ring = [ [ -d, -d ], [ d, -d ], [ d, d ], [ -d, d ], [ -d, -d ] ].map { |x, y| FACTORY.point(lon + x, LAT + y) }
    @area.boulders.create!(polygon: FACTORY.polygon(FACTORY.linear_ring(ring)), **attrs)
  end

  def hull = CragHulls.crags([ @area.id ])[@area.id]

  test "one boulder gives a polygon round it, with a margin" do
    boulder_at(0)
    assert_equal "Polygon", hull[:geometry].geometry_type.type_name
    assert hull[:geometry].contains?(FACTORY.point(LON, LAT))
    assert_in_delta 2 * Math.sqrt(2) * (25 + 7), hull[:diameter_m], 15
  end

  test "sectors far apart still make one polygon round them all" do
    boulder_at(0)
    boulder_at(300)
    assert_equal "Polygon", hull[:geometry].geometry_type.type_name
    assert hull[:diameter_m] > 300
  end

  test "hidden and left-out boulders don't shape the hull, nor problems on them" do
    boulder_at(0)
    boulder_at(500, hidden: true)
    outlier = boulder_at(800, ignore_for_area_hull: true)
    @area.problems.create!(name: "Out there", steepness: "wall", boulder: outlier, lat: LAT, lon: LON + 800 / 70_700.0)
    @area.problems.create!(name: "Secret", steepness: "wall", hidden: true, lat: LAT, lon: LON + 600 / 70_700.0)

    assert hull[:diameter_m] < 120
  end

  test "estimated problem locations don't shape the hull" do
    boulder_at(0)
    @area.problems.create!(name: "Guessed", steepness: "wall", lat: LAT + 0.02, lon: LON, location_estimated: true)
    assert hull[:diameter_m] < 120
  end

  test "points outside Great Britain (lat and lon swapped) don't shape the hull" do
    boulder_at(0)
    # Saving these is refused now; rows from before that may still exist
    @area.problems.create!(name: "Swapped", steepness: "wall").update_column(:location, FACTORY.point(LAT, LON))
    @area.problems.create!(name: "Stray GPS", steepness: "wall").update_column(:location, FACTORY.point(11.4, 23.3))
    assert hull[:diameter_m] < 120
  end

  test "a crag with only located problems gets a hull; one with nothing gets none" do
    @area.problems.create!(name: "Lone", steepness: "wall", lat: LAT, lon: LON)
    empty = Area.create!(name: "Empty", slug: "empty", published: true)
    hulls = CragHulls.crags([ @area.id, empty.id ])
    assert hulls.key?(@area.id)
    assert_not hulls.key?(empty.id)
  end

  test "a group hull covers every crag hull in it" do
    boulder_at(0)
    other = Area.create!(name: "Other", slug: "other", published: true)
    other.problems.create!(name: "Far", steepness: "wall", lat: LAT + 0.02, lon: LON + 0.02)
    hulls = CragHulls.crags([ @area.id, other.id ])

    group = CragHulls.group(hulls.values)
    assert group[:geometry].contains?(FACTORY.point(LON, LAT))
    assert group[:geometry].contains?(FACTORY.point(LON + 0.02, LAT + 0.02))
    assert group[:geometry].contains?(FACTORY.point(LON + 0.01, LAT + 0.01)), "covers the ground between"
    assert_nil CragHulls.group([])
  end

  test "shape zoom: bigger hulls show sooner, within the limits" do
    assert_equal 12, CragHulls.shape_zoom(5_000, LAT, min: 12, max: 15)
    assert_equal 15, CragHulls.shape_zoom(10, LAT, min: 12, max: 15)
    assert_operator CragHulls.shape_zoom(400, LAT, min: 12, max: 15), :<, CragHulls.shape_zoom(100, LAT, min: 12, max: 15)
    assert_operator CragHulls.shape_zoom(1_000, LAT, min: 8, max: 14, min_pixels: 40), :>, CragHulls.shape_zoom(1_000, LAT, min: 8, max: 14)
  end
end
