require "test_helper"

# The public "Browse by boulder" page: each boulder with its photos and problems
class AreaBouldersTest < ActionDispatch::IntegrationTest
  setup do
    @area = Area.create!(name: "Bonehill", slug: "bonehill", published: true)
  end

  def problem(name, grade: "5", **attrs)
    @area.problems.create!({ name: name, grade: grade, steepness: "wall", lat: 50.6, lon: -3.9 }.merge(attrs))
  end

  def topo_with(*problems_and_x, published: true)
    topo = Topo.new(published: published)
    topo.photo.attach(io: StringIO.new("fake image"), filename: "topo.jpg", content_type: "image/jpeg")
    topo.save!
    problems_and_x.each do |problem, x|
      Line.create!(problem: problem, topo: topo,
                   coordinates: [ { "x" => x, "y" => 0.9 }, { "x" => x, "y" => 0.5 }, { "x" => x + 0.05, "y" => 0.1 } ])
    end
    topo
  end

  def section(id) = css_select("details##{id}").first

  test "lists boulders A to Z, unnamed ones last, with counts and grade range" do
    zebra = @area.boulders.create!(name: "Zebra Block")
    apple = @area.boulders.create!(name: "Apple Boulder")
    unnamed = @area.boulders.create!
    problem("Easy Slab", grade: "3+", boulder: apple)
    problem("Hard Arete", grade: "6b", boulder: apple)
    problem("Stripes", boulder: zebra)
    problem("Nameless", boulder: unnamed)
    @area.boulders.create!(name: "Empty Block") # no problems: not listed

    get area_boulders_url(@area.slug)

    assert_response :success
    assert_select "h1", /Boulders at Bonehill\s*\(3\)/
    assert_equal [ "boulder-#{apple.id}", "boulder-#{zebra.id}", "boulder-#{unnamed.id}" ],
                 css_select("details").map { |d| d["id"] }
    assert_match(/Apple Boulder\s*2 problems · 3\+–6b/, section("boulder-#{apple.id}").text.squish)
    assert_match "Unnamed boulder", section("boulder-#{unnamed.id}").text
    assert_no_match "Empty Block", response.body
  end

  test "an opened boulder shows its photos numbered left to right, then problems with no photo" do
    boulder = @area.boulders.create!(name: "Main Block")
    other = @area.boulders.create!(name: "Other Block")
    right = problem("Right Arete", grade: "6a", boulder: boulder)
    left = problem("Left Wall", grade: "4+", boulder: boulder, sit_start: true)
    problem("Unphotographed", grade: "3", boulder: boulder)
    elsewhere = problem("Over There", boulder: other)
    topo_with([ right, 0.7 ], [ left, 0.2 ], [ elsewhere, 0.5 ]) # one photo shows both boulders

    get area_boulders_url(@area.slug)

    main = section("boulder-#{boulder.id}")
    assert_equal 1, main.css("img[src^='/proxy/topos/'][loading=lazy]").size
    # Only this boulder's lines, numbered from 1, each number a link to its problem
    assert_equal %w[1 2], main.css("svg text").map(&:text)
    assert_equal [ area_problem_path(@area, left), area_problem_path(@area, right) ], main.css("svg a").map { |a| a["href"] }
    rows = main.css("ol li").map { |li| li.text.squish }
    assert_match(/1 Left Wall sit start 4\+/, rows[0])
    assert_match(/2 Right Arete 6a/, rows[1])
    assert_match "No photo yet", main.text
    assert_match "Unphotographed", main.text

    # The other boulder gets the same photo with only its own line, numbered 1 again
    there = section("boulder-#{other.id}")
    assert_equal %w[1], there.css("svg text").map(&:text)
  end

  test "problems on no boulder go last; hidden, unlocated and unpublished-photo ones stay out" do
    boulder = @area.boulders.create!(name: "Main Block")
    hidden_boulder = @area.boulders.create!(name: "Out Of Scope", hidden: true)
    shown = problem("Shown Wall", boulder: boulder)
    problem("Loose Problem")
    problem("Hidden Problem", boulder: boulder, hidden: true)
    problem("On Hidden Boulder", boulder: hidden_boulder)
    @area.problems.create!(name: "Unlocated", grade: "3", steepness: "slab", boulder: boulder)
    topo_with([ shown, 0.3 ], published: false)

    get area_boulders_url(@area.slug)

    assert_equal [ "boulder-#{boulder.id}", "boulder-none" ], css_select("details").map { |d| d["id"] }
    assert_match "Not on a boulder yet", section("boulder-none").text
    assert_match "Loose Problem", section("boulder-none").text
    assert_empty css_select("details img"), "an unpublished photo isn't shown"
    assert_match "Shown Wall", response.body
    %w[Hidden\ Problem On\ Hidden\ Boulder Out\ Of\ Scope Unlocated].each { |name| assert_no_match name, response.body }
  end

  test "the area page and problems list link here; unpublished areas are hidden" do
    problem("Wall", boulder: @area.boulders.create!(name: "Main Block"))

    get area_url(@area.slug)
    assert_select "a[href=?]", area_boulders_path(@area.slug), text: /Browse by boulder \(1\)/
    get area_problems_url(@area.slug)
    assert_select "a[href=?]", area_boulders_path(@area.slug), text: "By boulder"

    hidden = Area.create!(name: "Combestone", slug: "combestone", published: false)
    get area_boulders_url(hidden.slug)
    assert_response :not_found
  end

  test "an area with nothing on a boulder doesn't offer the page" do
    problem("Loose Problem")
    get area_url(@area.slug)
    assert_select "a[href=?]", area_boulders_path(@area.slug), count: 0
  end
end
