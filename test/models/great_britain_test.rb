require "test_helper"

class GreatBritainTest < ActiveSupport::TestCase
  test "Dartmoor is in, France and swapped coordinates are out" do
    assert GreatBritain.cover?(50.58, -3.9)
    assert_not GreatBritain.cover?(48.4, 2.6)
    assert_not GreatBritain.cover?(-3.9, 50.58)
  end

  test "says what's wrong: swapped, missing minus sign, or just elsewhere" do
    assert_match(/wrong way round/, GreatBritain.problem_with(FACTORY.point(50.58, -3.9)))
    assert_match(/minus sign/, GreatBritain.problem_with(FACTORY.point(3.9, 50.58)))
    assert_match(/Check the position/, GreatBritain.problem_with(FACTORY.point(11.4, 23.3)))
    assert_nil GreatBritain.problem_with(FACTORY.point(-3.9, 50.58))
  end

  test "checks every corner of an outline and every point of a path" do
    ring = [ [ -3.9, 50.58 ], [ -3.9, 50.59 ], [ 3.9, 50.59 ], [ -3.9, 50.58 ] ].map { |x, y| FACTORY.point(x, y) }
    assert_not GreatBritain.covers_geometry?(FACTORY.polygon(FACTORY.linear_ring(ring)))
    assert_not GreatBritain.covers_geometry?(FACTORY.line_string([ FACTORY.point(-3.9, 50.58), FACTORY.point(-3.9, 5.0) ]))
    assert GreatBritain.covers_geometry?(FACTORY.line_string([ FACTORY.point(-3.9, 50.58), FACTORY.point(-3.8, 50.6) ]))
  end

  test "problems, boulders and parking outside Great Britain aren't saved" do
    area = Area.create!(name: "Swap Tor", slug: "swap-tor", published: true)
    problem = area.problems.new(name: "Swapped", steepness: "wall", lat: "-3.9", lon: "50.58")
    assert_not problem.save
    assert_match(/wrong way round/, problem.errors[:location].first)

    assert_not area.boulders.new(location: FACTORY.point(11.4, 23.3)).valid?
    assert_not Poi.new(poi_type: "parking", name: "Lay-by", location: FACTORY.point(3.7, 50.6)).valid?
    assert area.problems.new(name: "Fine", steepness: "wall", lat: "50.58", lon: "-3.9").valid?
  end
end
