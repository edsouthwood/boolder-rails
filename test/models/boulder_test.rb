require "test_helper"

class BoulderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # ~11 m square boulder centred on (LON, LAT)
  LON = -3.9
  LAT = 50.6
  D = 0.0001

  setup do
    @area = Area.create!(name: "Bonehill", slug: "bonehill-boulders", published: true)
  end

  def square(lon = LON, lat = LAT, d = D)
    FACTORY.polygon(FACTORY.linear_ring([
      [ lon - d, lat - d ], [ lon + d, lat - d ], [ lon + d, lat + d ], [ lon - d, lat + d ], [ lon - d, lat - d ]
    ].map { |x, y| FACTORY.point(x, y) }))
  end

  def topo(published: true)
    t = Topo.new(published: published)
    t.photo.attach(io: StringIO.new("fake image"), filename: "topo.jpg", content_type: "image/jpeg")
    t.save!
    t
  end

  # Problem on the boulder edge at the given compass bearing, drawn on the given topo
  def problem_at(bearing, topo)
    rad = bearing * Math::PI / 180
    lon = LON + D * Math.sin(rad) / [ Math.sin(rad).abs, Math.cos(rad).abs ].max
    lat = LAT + D * Math.cos(rad) / [ Math.sin(rad).abs, Math.cos(rad).abs ].max
    problem = @area.problems.create!(steepness: "wall", lat: lat, lon: lon)
    Line.create!(problem: problem, topo: topo)
    problem
  end

  test "recompute_topos! links topos and orders them anti-clockwise from the biggest gap" do
    boulder = perform_enqueued_jobs { @area.boulders.create!(polygon: square) }
    north, east, west = topo, topo, topo
    problem_at(0, north)
    problem_at(90, east)
    problem_at(270, west)
    # The biggest gap is south (90° → 270°), so the walk starts after it and goes
    # anti-clockwise: east (90°), north (0°), west (270°)

    boulder.recompute_topos!

    assert_equal [ boulder.id ] * 3, [ east, north, west ].map { |t| t.reload.boulder_id }
    assert_equal [ 0, 1, 2 ], [ east, north, west ].map { |t| t.reload.position }
  end

  test "recompute_topos! ignores unpublished topos and unlinks ones no longer on the boulder" do
    boulder = @area.boulders.create!(polygon: square)
    hidden = topo(published: false)
    problem_at(0, hidden)
    stale = topo
    stale.update_columns(boulder_id: boulder.id, position: 5)

    boulder.recompute_topos!

    assert_nil hidden.reload.boulder_id
    assert_nil stale.reload.boulder_id
  end

  test "saving a problem location links its topo automatically" do
    boulder = @area.boulders.create!(polygon: square)
    t = topo
    problem = @area.problems.create!(steepness: "wall")
    Line.create!(problem: problem, topo: t)

    perform_enqueued_jobs { problem.update!(lat: LAT + D, lon: LON) }
    assert_equal boulder.id, t.reload.boulder_id

    # Moving it well away unlinks it again (the job runs for the old spot too)
    perform_enqueued_jobs { problem.update!(lat: LAT + 1, lon: LON) }
    assert_nil t.reload.boulder_id
  end

  test "changing a boulder outline or deleting it updates its topos" do
    t = topo
    problem_at(0, t)
    boulder = perform_enqueued_jobs { @area.boulders.create!(polygon: square) }
    assert_equal boulder.id, t.reload.boulder_id

    perform_enqueued_jobs { boulder.update!(polygon: square(LON + 1)) }
    assert_nil t.reload.boulder_id

    perform_enqueued_jobs { boulder.update!(polygon: square) }
    assert_equal boulder.id, t.reload.boulder_id

    boulder.destroy!
    assert_nil t.reload.boulder_id
  end

  test "nothing is enqueued for a problem without a boulder" do
    assert_no_enqueued_jobs(only: RecomputeBoulderToposJob) do
      @area.problems.create!(steepness: "wall", lat: LAT + 1, lon: LON)
    end
  end
  test "placed boulders have an outline; unplaced ones are just a name" do
    drawn = @area.boulders.create!(polygon: square)
    named = @area.boulders.create!(name: "Photo Arête")

    assert_equal [ drawn ], @area.boulders.placed.to_a
    assert_equal [ named ], @area.boulders.unplaced.to_a
    assert_equal "Photo Arête", named.display_name
    assert_equal "Boulder ##{drawn.id}", drawn.display_name
  end

  test "names are unique within an area, ignoring case, and blanks are no name" do
    @area.boulders.create!(name: "Photo Arête")

    assert_not @area.boulders.new(name: "photo arête").valid?
    assert Area.create!(name: "Other", slug: "other-names").boulders.new(name: "Photo Arête").valid?
    assert_nil @area.boulders.create!(name: "  ").name
  end

  test "saving an outline claims the located problems on it that have no boulder" do
    listed = @area.boulders.create!(name: "Listed")
    free = @area.problems.create!(steepness: "wall", lat: LAT, lon: LON)
    assigned = @area.problems.create!(steepness: "wall", lat: LAT, lon: LON, boulder: listed)

    drawn = @area.boulders.create!(polygon: square)

    assert_equal drawn, free.reload.boulder
    assert_equal listed, assigned.reload.boulder
  end

  test "a newly located problem with no boulder takes the outline it sits on" do
    drawn = @area.boulders.create!(polygon: square)
    problem = @area.problems.create!(steepness: "wall")
    assert_nil problem.boulder

    problem.update!(lat: LAT, lon: LON)
    assert_equal drawn, problem.reload.boulder

    elsewhere = @area.boulders.create!(name: "Elsewhere")
    moved = @area.problems.create!(steepness: "wall", boulder: elsewhere)
    moved.update!(lat: LAT, lon: LON)
    assert_equal elsewhere, moved.reload.boulder, "an explicit boulder is kept"
  end

  test "a problem's boulder must be in its area" do
    other = Area.create!(name: "Other", slug: "other-area").boulders.create!(name: "There")
    problem = @area.problems.new(steepness: "wall", boulder: other)

    assert_not problem.valid?
    assert_includes problem.errors[:boulder], "must be in the same area"
  end

  test "absorb takes over another boulder's name and problems" do
    drawn = @area.boulders.create!(polygon: square)
    listed = @area.boulders.create!(name: "Photo Arête")
    problem = @area.problems.create!(steepness: "wall", boulder: listed)

    drawn.absorb!(listed)

    assert_equal "Photo Arête", drawn.reload.name
    assert_equal drawn, problem.reload.boulder
    assert_not Boulder.exists?(listed.id)
    assert_raises(ArgumentError) { drawn.absorb!(drawn) }
  end

  test "deleting a boulder leaves its problems without one" do
    listed = @area.boulders.create!(name: "Gone")
    problem = @area.problems.create!(steepness: "wall", boulder: listed)

    listed.destroy!
    assert_nil problem.reload.boulder_id
  end

  # Metres from a problem's spot to the boulder's outline (0 when on or inside it)
  def metres_off(boulder, problem)
    Boulder.where(id: boulder.id).pick(Arel.sql(Boulder.sanitize_sql_array([
      "ST_Distance(ST_ExteriorRing(polygon::geometry)::geography, ST_GeogFromText(?))", "SRID=4326;#{problem.location.as_text}"
    ])))
  end

  def assert_spread(boulder, problems)
    problems.map(&:location).combination(2).each { |a, b| assert_operator boulder.metres_between(a, b), :>=, 1 }
  end

  test "drawing an outline gives its unlocated problems estimated spots spread along it" do
    boulder = @area.boulders.create!(name: "Cracked Boulder")
    listed = 3.times.map { |i| @area.problems.create!(steepness: "wall", name: "Listed #{i}", boulder: boulder) }
    assert listed.all? { |p| p.reload.location.nil? }, "a name alone has nothing to go on"

    boulder.update!(polygon: square)

    listed.each(&:reload)
    assert listed.all?(&:location_estimated?)
    listed.each { |p| assert_operator metres_off(boulder, p), :<, 0.5 }
    assert_spread(boulder, listed)
  end

  test "a map pin gives a boulder's unlocated problems spots round it, and hand-placed ones never move" do
    boulder = @area.boulders.create!(name: "Pinned")
    placed = @area.problems.create!(steepness: "wall", name: "Placed", boulder: boulder, lat: LAT + 0.001, lon: LON)
    listed = 2.times.map { |i| @area.problems.create!(steepness: "wall", name: "Listed #{i}", boulder: boulder) }
    pin = FACTORY.point(LON, LAT)

    boulder.update!(location: pin)

    listed.each(&:reload)
    assert listed.all?(&:location_estimated?)
    listed.each { |p| assert_operator boulder.metres_between(p.location, pin), :<, 3 }
    assert_spread(boulder, listed)
    assert_equal LAT + 0.001, placed.reload.lat
    assert_not placed.location_estimated?
  end

  test "a boulder's pin is used on its outline, and a crowded small outline still spreads its problems" do
    boulder = @area.boulders.create!(name: "Busy", location: FACTORY.point(LON, LAT))
    listed = 25.times.map { |i| @area.problems.create!(steepness: "wall", name: "Listed #{i}", boulder: boulder) }

    boulder.place_at_pin!

    listed.each(&:reload)
    assert listed.all?(&:location_estimated?)
    assert_spread(boulder, listed)
    listed.each { |p| assert_operator boulder.metres_between(p.location, boulder.location), :<, 12 }
  end

  test "moving an outline takes its estimated problems with it; hand-placed ones stay" do
    boulder = @area.boulders.create!(name: "Placeholder", location: FACTORY.point(LON, LAT))
    listed = 2.times.map { |i| @area.problems.create!(steepness: "wall", name: "Listed #{i}", boulder: boulder) }
    boulder.place_at_pin!
    by_hand = listed.first.reload
    by_hand.update!(location: FACTORY.point(by_hand.lon, by_hand.lat + 0.00001)) # dragged a little
    assert_not by_hand.location_estimated?
    hand_spot = by_hand.location

    boulder.update!(polygon: square(LON + 0.0002)) # dragged about 14 m east

    estimated = listed.last.reload
    assert estimated.location_estimated?
    assert_operator metres_off(boulder, estimated), :<, 0.5
    assert_equal hand_spot, by_hand.reload.location
  end

  test "a problem already located is left alone when its boulder is drawn" do
    boulder = @area.boulders.create!(name: "Drawn later")
    problem = @area.problems.create!(steepness: "wall", name: "Placed", boulder: boulder, lat: LAT + 0.01, lon: LON)

    boulder.update!(polygon: square)

    assert_equal LAT + 0.01, problem.reload.lat
    assert_not problem.location_estimated?
  end
end
