require "test_helper"

class GridReferencePagesTest < ActionDispatch::IntegrationTest
  setup do
    @area = Area.create!(name: "Grid Tor", slug: "grid-tor", published: true)
    @problem = @area.problems.create!(name: "Pinned", grade: "5", steepness: "wall", location: FACTORY.point(-3.7546, 50.5797))
  end

  test "a problem page shows the problem's grid reference" do
    get area_problem_path(@area, @problem)
    assert_select "p[title^='Ordnance Survey']", text: /Grid ref SX 75\d\d 77\d\d/
  end

  test "an area page shows the area's and each parking spot's grid reference" do
    poi = Poi.create!(name: "Haytor lower car park", short_name: "Haytor", location: FACTORY.point(-3.7480, 50.5790))
    @area.poi_routes.create!(poi: poi, distance: 10, transport: "walking")
    get area_path(@area)
    assert_select "p[title^='Ordnance Survey']", text: /Grid ref SX \d{3} \d{3}/, count: 2
  end

  test "a problem with no location shows no grid reference" do
    get area_problem_path(@area, @area.problems.create!(name: "Lost", grade: "5", steepness: "wall"))
    assert_select "p[title^='Ordnance Survey']", count: 0
  end
end
