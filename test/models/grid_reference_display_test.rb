require "test_helper"

# The OS grid references shown on problem and area pages (GridReference does the maths).
class GridReferenceDisplayTest < ActiveSupport::TestCase
  HAYTOR = FACTORY.point(-3.7546, 50.5797)

  setup do
    @area = Area.create!(name: "Grid Tor", slug: "grid-tor", published: true)
  end

  test "an exactly placed problem gets an eight-figure reference" do
    problem = @area.problems.create!(name: "Exact", grade: "5", steepness: "wall", location: HAYTOR)
    assert_equal 8, problem.grid_reference.figures
    assert_match(/\ASX 75\d\d 77\d\d\z/, problem.grid_reference.to_s)
  end

  test "a problem whose position is an estimate gets six figures, so it doesn't look exact" do
    problem = @area.problems.create!(name: "Guess", grade: "5", steepness: "wall", location: HAYTOR, location_estimated: true)
    assert_equal 6, problem.grid_reference.figures
  end

  test "a problem with no location has no reference" do
    assert_nil @area.problems.create!(name: "Lost", grade: "5", steepness: "wall").grid_reference
  end

  test "an area's reference is the middle of its problems" do
    @area.problems.create!(name: "West", grade: "5", steepness: "wall", location: FACTORY.point(-3.7560, 50.5790))
    @area.problems.create!(name: "East", grade: "5", steepness: "wall", location: FACTORY.point(-3.7530, 50.5800))
    assert_equal GridReference.from_point(FACTORY.point(-3.7545, 50.5795)).to_s, @area.grid_reference.to_s
  end

  test "an area with nothing placed has no reference" do
    assert_nil @area.grid_reference
  end

  test "a parking spot gets a six-figure reference" do
    poi = Poi.create!(name: "Haytor lower car park", short_name: "Haytor", location: HAYTOR)
    assert_equal 6, poi.grid_reference.figures
  end
end
