require "test_helper"

class AreaTest < ActiveSupport::TestCase
  test "bounds returns nil corners when the area has no boulders or located problems" do
    area = Area.create!(name: "Empty", slug: "empty-bounds-test")

    assert_nil area.bounds[:south_west]
    assert_nil area.bounds[:north_east]
  end

  test "serialized_bounds falls back to the default viewport when there is no geometry" do
    area = Area.create!(name: "Empty", slug: "empty-serialized-bounds-test")

    assert_equal(
      {
        south_west: { lat: Area::DEFAULT_BOUNDS[:south_west][:lat], lng: Area::DEFAULT_BOUNDS[:south_west][:lon] },
        north_east: { lat: Area::DEFAULT_BOUNDS[:north_east][:lat], lng: Area::DEFAULT_BOUNDS[:north_east][:lon] }
      },
      area.serialized_bounds
    )
  end

  test "bounds derives a box from located problems when the area has no boulders" do
    area = Area.create!(name: "Problems only", slug: "problems-only-bounds-test")
    point = ->(lon, lat) { RGeo::Geographic.spherical_factory(srid: 4326).point(lon, lat) }

    area.problems.create!(steepness: "slab", location: point.call(-4.0, 50.5))
    area.problems.create!(steepness: "slab", location: point.call(-3.8, 50.6))

    sw = area.bounds[:south_west]
    ne = area.bounds[:north_east]

    assert_in_delta(-4.0, sw.lon, 1e-6)
    assert_in_delta 50.5, sw.lat, 1e-6
    assert_in_delta(-3.8, ne.lon, 1e-6)
    assert_in_delta 50.6, ne.lat, 1e-6
  end

  test "offline_version changes when anything saved for offline changes" do
    area = Area.create!(name: "Versioned", slug: "offline-version-test")
    point = RGeo::Geographic.spherical_factory(srid: 4326).point(-4.0, 50.5)
    versions = [ area.offline_version ]
    assert_equal versions.last, area.reload.offline_version, "stable when nothing changes"

    problem = area.problems.create!(steepness: "slab", location: point)
    versions << area.reload.offline_version

    travel 1.second
    problem.update!(name: "Renamed")
    versions << area.reload.offline_version

    topo = Topo.new(published: true)
    topo.photo.attach(io: StringIO.new("fake image"), filename: "topo.jpg", content_type: "image/jpeg")
    topo.save!
    Line.create!(problem: problem, topo: topo)
    versions << area.reload.offline_version

    travel 1.second
    topo.photo.attach(io: StringIO.new("new image"), filename: "topo2.jpg", content_type: "image/jpeg")
    versions << area.reload.offline_version

    area.cover.attach(io: StringIO.new("cover"), filename: "cover.jpg", content_type: "image/jpeg")
    versions << area.reload.offline_version

    parking = Poi.create!(name: "Lay-by", location: point)
    route = PoiRoute.create!(area: area, poi: parking, distance: 300, transport: "walking")
    versions << area.reload.offline_version

    travel 1.second
    parking.update!(name: "Car park")
    versions << area.reload.offline_version

    assert_equal versions.uniq, versions, "every change produces a new version"

    route.destroy!
    assert_not_equal versions.last, area.reload.offline_version, "taking parking off changes it too"
  end

  test "offline_versions batches several areas and matches offline_version" do
    one = Area.create!(name: "One", slug: "offline-versions-one")
    two = Area.create!(name: "Two", slug: "offline-versions-two")
    one.problems.create!(steepness: "slab", location: RGeo::Geographic.spherical_factory(srid: 4326).point(-4.0, 50.5))

    versions = Area.offline_versions([ one.reload, two.reload ])
    assert_equal({ one.id => one.offline_version, two.id => two.offline_version }, versions)
    assert_not_equal versions[one.id], versions[two.id]
  end

  test "nearest_to finds the closest area by problem or boulder, within the limit" do
    f = RGeo::Geographic.spherical_factory(srid: 4326)
    near = Area.create!(name: "Near", slug: "near-test")
    far = Area.create!(name: "Far", slug: "far-test")
    near.problems.create!(steepness: "slab", location: f.point(-3.9000, 50.5800))
    far.boulders.create!(polygon: f.polygon(f.linear_ring([ f.point(-3.9100, 50.5800), f.point(-3.9099, 50.5800),
                                                            f.point(-3.9099, 50.5801), f.point(-3.9100, 50.5800) ])))

    area, metres = Area.nearest_to(f.point(-3.9001, 50.5800))
    assert_equal near, area
    assert_in_delta 7, metres, 2

    area, = Area.nearest_to(f.point(-3.9101, 50.5800))
    assert_equal far, area

    assert_nil Area.nearest_to(f.point(-3.5, 50.3))
    assert_nil Area.nearest_to(nil)
  end

  test "unique_slug_for avoids existing slugs, ignoring case" do
    Area.new(name: "New Crag", slug: "New-Crag").save!(validate: false) # older crags have capitals
    Area.create!(name: "New Crag 2", slug: "new-crag-2")

    assert_equal "new-crag-3", Area.unique_slug_for("New Crag")
    assert_equal "other-crag", Area.unique_slug_for("Other Crag")
    assert_equal "levels-2", Area.unique_slug_for("Levels")
    assert_equal "odd-name", Area.unique_slug_for("Odd_name")
  end

  test "new slugs must be tidy and unused" do
    Area.new(name: "Holwell", slug: "HolwellTor").save!(validate: false)
    errors = ->(slug) { Area.new(name: "X", slug: slug).tap(&:validate).errors[:slug].join }

    [ "Hound Tor", "HoundTor", "hound_tor", "hound--tor", "-hound", "hound/tor", "hound-tor\n" ].each do |slug|
      assert_includes errors.(slug), "lower-case", slug.inspect
    end
    assert_includes errors.("levels"), "another page"
    assert_includes errors.("holwelltor"), "another crag"
    assert_equal "can't be blank", errors.("")
    assert_empty errors.("hound-tor-2")
  end

  test "an older slug with capitals can stay, but can't be changed to another bad one" do
    area = Area.new(name: "Holwell", slug: "HolwellTor")
    area.save!(validate: false)

    assert area.update(name: "Holwell Tor")
    assert_not area.update(slug: "Holwell Tor")
    assert_equal "HolwellTor", area.to_param
    assert area.update(slug: "holwelltor")
  end
end
