require "test_helper"

class ProblemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @area = Area.create!(name: "Bonehill", slug: "bonehill", published: true)
    @problem = @area.problems.create!(name: "Flagpole", grade: "5", steepness: "wall")
    topo = Topo.new
    topo.photo.attach(io: StringIO.new("fake image"), filename: "topo.jpg", content_type: "image/jpeg")
    topo.save!
    @line = Line.create!(problem: @problem, topo: topo,
                         coordinates: [ { "x" => 0.2, "y" => 0.9 }, { "x" => 0.3, "y" => 0.5 }, { "x" => 0.4, "y" => 0.1 } ])
  end

  test "structured data is valid JSON, even with apostrophes and tags in names" do
    @problem.update!(name: %q(Foal's "Chopper" </script>), location: FACTORY.point(-3.7657, 50.5739))

    get area_problem_path(@area, @problem)

    script = css_select('script[type="application/ld+json"]').find { |s| JSON.parse(s.text)["@type"] == "Place" }
    data = JSON.parse(script.text)
    assert_equal "Place", data["@type"]
    assert_equal %q(Foal's "Chopper" </script> (5)), data["name"]
    assert_equal "Bonehill", data.dig("containedInPlace", "name")
    assert_in_delta 50.5739, data.dig("geo", "latitude")
    assert_in_delta(-3.7657, data.dig("geo", "longitude"))
    assert_not_includes script.to_html, "</script> ("
  end

  test "the description keeps its line breaks and escapes HTML" do
    @problem.update!(description: "Sit start matched on crimp\r\nBlocky ledge <b>isn't</b> used\r\n\r\nTop out right")

    get area_problem_path(@area, @problem)

    paragraphs = css_select("p").map(&:inner_html)
    assert_includes paragraphs, "Sit start matched on crimp\n<br>Blocky ledge &lt;b&gt;isn't&lt;/b&gt; used"
    assert_includes paragraphs, "Top out right"
  end

  test "breadcrumb structured data runs Dartmoor, area, problem" do
    get area_problem_path(@area, @problem)

    crumbs = css_select('script[type="application/ld+json"]').map { |s| JSON.parse(s.text) }
                                                            .find { |d| d["@type"] == "BreadcrumbList" }
    items = crumbs["itemListElement"]
    assert_equal [ 1, 2, 3 ], items.map { |i| i["position"] }
    assert_equal [ "Dartmoor", "Bonehill", "Flagpole" ], items.map { |i| i["name"] }
    assert_equal [ areas_url, area_url(@area), area_problem_url(@area, @problem) ], items.map { |i| i["item"] }
  end

  test "the breadcrumb names the problem's boulder when it has one" do
    get area_problem_url(@area.slug, @problem)
    assert_select "div", text: "Photo Arête", count: 0

    boulder = @area.boulders.create!(name: "Photo Arête")
    @problem.update!(boulder: boulder)
    get area_problem_url(@area.slug, @problem)
    assert_select "div", text: "Photo Arête"
    # It opens the boulder on the area's boulders page
    assert_select "a[href=?]", area_boulders_path(@area, anchor: "boulder-#{boulder.id}"), text: "Photo Arête"
  end

  test "shows start hold markers when the line has them" do
    @line.update!(start_holds: [ { "x" => 0.18, "y" => 0.86 }, { "x" => 0.25, "y" => 0.84 } ])

    get area_problem_url(@area.slug, @problem)

    assert_response :success
    assert_select "[title='Start hold']", 2
    assert_select "div[style*='left:18.0%; top:86.0%']"
    assert_match "Start holds", response.body
  end

  test "shows no start hold markers when the line has none" do
    get area_problem_url(@area.slug, @problem)

    assert_response :success
    assert_select "[title='Start hold']", 0
    assert_no_match "Start holds", response.body
  end

  test "shades not-in areas when the line has them" do
    @line.update!(excluded_areas: [ [ { "x" => 0.1, "y" => 0.1 }, { "x" => 0.3, "y" => 0.1 }, { "x" => 0.2, "y" => 0.4 } ] ])

    get area_problem_url(@area.slug, @problem)

    assert_select "svg[aria-label='Not in'] polygon[points='40.0,30.0 120.0,30.0 80.0,120.0']"
    assert_match "Not in", response.body
  end

  test "draws start areas as smooth shapes, with a legend" do
    @line.update!(start_areas: [ [ { "x" => 0.1, "y" => 0.1 }, { "x" => 0.3, "y" => 0.1 }, { "x" => 0.3, "y" => 0.3 }, { "x" => 0.1, "y" => 0.3 } ] ])

    get area_problem_url(@area.slug, @problem)

    assert_select "svg[aria-label='Start area'] path[d^='M 40.0,30.0 C ']", 2
    assert_match "Start area", response.body
  end

  test "a portrait photo is shown whole, with its drawing the same shape" do
    @line.topo.photo.blob.update!(metadata: { "analyzed" => true, "identified" => true, "width" => 900, "height" => 1200 })
    @line.update!(excluded_areas: [ [ { "x" => 0.1, "y" => 0.1 }, { "x" => 0.3, "y" => 0.1 }, { "x" => 0.2, "y" => 0.4 } ] ])

    get area_problem_url(@area.slug, @problem)

    assert_select "[data-topo-image-box][style*='aspect-ratio: 0.75']"
    assert_select "[data-topo-line-height-value='533.3']"
    assert_select "svg[viewBox='0 0 400 533.3']", 2
    assert_select "svg[aria-label='Not in'] polygon[points='40.0,53.3 120.0,53.3 80.0,213.3']"
  end

  test "an older, cropped photo keeps its 4:3 drawing" do
    @line.topo.update!(uncropped: false)

    get area_problem_url(@area.slug, @problem)

    assert_select "[data-topo-image-box][style*='aspect-ratio: 1.3333']"
    assert_select "svg[viewBox='0 0 400 300']"
  end

  test "shows no not-in shading when the line has none" do
    get area_problem_url(@area.slug, @problem)

    assert_select "svg[aria-label='Not in']", 0
  end

  test "browse by grade lists published, located problems of that grade, topos first" do
    @problem.update!(lat: 50.6, lon: -3.9)
    @area.problems.create!(name: "Legacy four", grade: "5a", steepness: "slab", lat: 50.6, lon: -3.9)
    @area.problems.create!(name: "Unplaced", grade: "5", steepness: "slab")
    hidden = Area.create!(name: "Hidden", slug: "hidden", published: false)
    hidden.problems.create!(name: "Secret", grade: "5", steepness: "wall", lat: 50.6, lon: -3.9)
    @area.problems.create!(name: "Harder", grade: "6b", steepness: "wall", lat: 50.6, lon: -3.9)

    get problems_url(grade: "5")

    assert_response :success
    assert_select "h1", "Problems by grade"
    assert_select "option[selected][value='5']", "5 (2)"
    assert_select "option[value='6b']", "6B (1)"
    assert_select "ul[role=list] li", 2
    assert_select "ul[role=list] li:first-child", /Flagpole/
    assert_select "ul[role=list] li", text: /Legacy four/
    assert_no_match "Unplaced", response.body
    assert_no_match "Secret", response.body
  end

  test "grades show with capitals while links keep the stored lowercase grade" do
    @problem.update!(grade: "6a+", lat: 50.6, lon: -3.9)

    get problems_url(grade: "6a+")
    assert_select "option[selected][value='6a+']", "6A+ (1)"
    assert_select "ul[role=list] li", text: /6A\+/

    get area_problem_url(@area.slug, @problem)
    assert_select "title", /6A\+/
    assert_no_match(/6a\+/, css_select("main, h1, body").first.text)
  end

  test "browse by grade falls back to a grade that has problems" do
    @problem.update!(lat: 50.6, lon: -3.9)
    get problems_url(grade: "9c")
    assert_response :success
    assert_select "option[selected][value='5']"
  end

  test "the topo has arrows to the photos to its left and right" do
    d = 0.0002
    ring = [ [ -d, -d ], [ d, -d ], [ d, d ], [ -d, d ], [ -d, -d ] ].map { |x, y| FACTORY.point(-3.9 + x, 50.6 + y) }
    @area.boulders.create!(polygon: FACTORY.polygon(FACTORY.linear_ring(ring)))
    @problem.update!(lat: 50.6 - d, lon: -3.9) # south face, looking north
    east = @area.problems.create!(name: "East Face", steepness: "wall", lat: 50.6, lon: -3.9 + d)
    topo = Topo.new
    topo.photo.attach(io: StringIO.new("fake image"), filename: "topo.jpg", content_type: "image/jpeg")
    topo.save!
    Line.create!(problem: east, topo: topo, coordinates: @line.coordinates)

    get area_problem_url(@area.slug, @problem)

    assert_select "a[data-topo-nav-target=right][href=?][title=?]",
                  area_problem_path(@area, east), "Photo to the right: East Face"
    assert_select "a[data-topo-nav-target=left]", count: 0
  end

  test "no arrows when the photo's direction can't be worked out" do
    get area_problem_url(@area.slug, @problem)
    assert_response :success
    assert_select "a[data-topo-nav-target]", count: 0
  end

  # A problem can be saved without a grade (e.g. added on the topo workbench with the grade left blank)
  test "an area's problem list puts problems without a grade last instead of failing" do
    @problem.update!(location: FACTORY.point(-3.7657, 50.5739))
    @area.problems.create!(name: "Hard One", grade: "6a", steepness: "wall", location: FACTORY.point(-3.7657, 50.5739))
    @area.problems.create!(name: "New Thing", grade: nil, steepness: "other", location: FACTORY.point(-3.7657, 50.5739))
    @area.problems.create!(name: "Blank Thing", grade: "", steepness: "other", location: FACTORY.point(-3.7657, 50.5739))

    get area_problems_path(@area)

    assert_response :success
    assert_equal [ "6A", "5", "No grade yet" ], css_select("h3").map { |heading| heading.text.strip }
    assert_match "New Thing", response.body
    assert_match "Blank Thing", response.body
  end

  test "a problem without a grade has a title and structured data that leave the grade out" do
    @problem.update!(grade: nil)

    get area_problem_path(@area, @problem)

    assert_response :success
    assert_select "title", /\AFlagpole - Bonehill/
    data = css_select('script[type="application/ld+json"]').map { |s| JSON.parse(s.text) }.find { |d| d["@type"] == "Place" }
    assert_equal "Flagpole", data["name"]
    assert_equal "Bouldering problem, at Bonehill on Dartmoor", data["description"]
  end

  test "a problem page lists variants even when one has no grade" do
    @area.problems.create!(name: "Flagpole Sit", grade: "6a", steepness: "wall", parent: @problem)
    @area.problems.create!(name: "Flagpole Project", grade: nil, steepness: "wall", parent: @problem)

    get area_problem_path(@area, @problem)

    assert_response :success
    assert_match "Flagpole Project", response.body
  end
end
