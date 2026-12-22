require "test_helper"

class LocationCheckTest < ActiveSupport::TestCase
  LAT = 50.6
  LON = -3.8

  setup do
    @area = Area.create!(name: "Check Tor", slug: "check-tor", published: true)
    4.times { |i| @area.problems.create!(name: "Near #{i}", steepness: "wall", lat: LAT + i * 0.0002, lon: LON) }
  end

  test "two problems a metre apart but 4 km from the crag are both listed, furthest first" do
    a = @area.problems.create!(name: "Stray A", steepness: "wall", lat: LAT + 0.036, lon: LON)
    b = @area.problems.create!(name: "Stray B", steepness: "wall", lat: LAT + 0.03601, lon: LON)
    suspects = LocationCheck.for_area(@area)
    assert_equal [ b, a ], suspects.map(&:record)
    assert_in_delta 4000, suspects.first.metres, 100
    assert_equal({ @area.id => 2 }, LocationCheck.counts([ @area.id ]))
  end

  test "a boulder pin on the wrong tor is listed; nearby ones aren't" do
    far = @area.boulders.create!(name: "Wrong Tor", location: FACTORY.point(LON + 0.05, LAT))
    @area.boulders.create!(name: "Right here", location: FACTORY.point(LON + 0.001, LAT))
    assert_equal [ far ], LocationCheck.for_area(@area).map(&:record)
  end

  test "rows from before the Great Britain rule are listed as outside it" do
    old = @area.problems.create!(name: "Old swap", steepness: "wall")
    old.update_column(:location, FACTORY.point(LAT, LON))
    suspect = LocationCheck.for_area(@area).sole
    assert_equal old, suspect.record
    assert suspect.outside_gb
  end

  test "a crag with too little mapped has no middle to be far from" do
    small = Area.create!(name: "Small", slug: "small", published: true)
    small.problems.create!(name: "One", steepness: "wall", lat: LAT, lon: LON)
    small.problems.create!(name: "Two", steepness: "wall", lat: LAT + 0.1, lon: LON)
    assert_empty LocationCheck.for_area(small)
  end
end
