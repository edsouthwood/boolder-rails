# Ported from bldr (test/models/grid_reference_test.rb), MIT licence; see CREDITS.md.
# Added: the Dartmoor reference test.
require "test_helper"

class GridReferenceTest < ActiveSupport::TestCase
  # British National Grid metres (EPSG:27700) -> 4326 point, as used around
  # Almscliff in organic_hull_test.rb.
  def bng_point(easting, northing)
    lon, lat = ActiveRecord::Base.connection.select_rows(
      "SELECT ST_X(g), ST_Y(g) FROM (SELECT ST_Transform(ST_SetSRID(ST_MakePoint(#{easting}, #{northing}), 27700), 4326) AS g) t"
    ).first.map(&:to_f)
    FACTORY.point(lon, lat)
  end

  # 4326 point -> [easting, northing] in BNG metres
  def to_bng(point)
    ActiveRecord::Base.connection.select_rows(
      "SELECT ST_X(g), ST_Y(g) FROM (SELECT ST_Transform(ST_SetSRID(ST_MakePoint(#{point.x}, #{point.y}), 4326), 27700) AS g) t"
    ).first.map(&:to_f)
  end

  def assert_bng(expected_easting, expected_northing, point, delta: 1)
    easting, northing = to_bng(point)
    assert_in_delta expected_easting, easting, delta
    assert_in_delta expected_northing, northing, delta
  end

  # --- real-world references ---

  # Unlike the tests below, this doesn't compare PROJ with itself. The tolerance
  # of about 200m allows for the 100m square and for the transform method used.
  test "to_point puts published summit references in the right place" do
    {
      "NN 166 712" => [ 56.7969, -5.0036 ], # Ben Nevis
      "SH 609 543" => [ 53.0685, -4.0762 ], # Snowdon
      "NY 215 072" => [ 54.4542, -3.2116 ]  # Scafell Pike
    }.each do |reference, (lat, lon)|
      point = GridReference.parse(reference).to_point
      assert_in_delta lat, point.y, 0.002, reference
      assert_in_delta lon, point.x, 0.003, reference
    end
  end

  # Haytor Rocks' summit, at its commonly published position (to about 100m).
  test "Dartmoor references land on the moor and come back the same" do
    point = GridReference.parse("SX 757 770").to_point
    assert_in_delta 50.5797, point.y, 0.002
    assert_in_delta(-3.7546, point.x, 0.003)
    assert_equal "SX 757 770", GridReference.from_point(point).to_s
  end

  # --- from_point ---

  test "from_point near Almscliff at each precision truncates rather than rounds" do
    point = bng_point(425_789.5, 449_678.5)

    assert_equal "SE 25 49", GridReference.from_point(point, digits: 4).to_s
    assert_equal "SE 257 496", GridReference.from_point(point).to_s
    assert_equal "SE 2578 4967", GridReference.from_point(point, digits: 8).to_s
    assert_equal "SE 25789 49678", GridReference.from_point(point, digits: 10).to_s
  end

  test "from_point defaults to six figures" do
    assert_equal 6, GridReference.from_point(bng_point(425_789.5, 449_678.5)).figures
  end

  test "from_point picks the right letters across the grid" do
    {
      "SV 90 10" => [ 90_050, 10_050 ],
      "SE 00 00" => [ 400_050, 400_050 ],
      "TV 00 00" => [ 500_050, 50 ],
      "NA 00 00" => [ 50, 900_050 ],
      "NT 00 00" => [ 300_050, 600_050 ],
      "HP 00 00" => [ 400_050, 1_200_050 ],
      "TQ 00 00" => [ 500_050, 100_050 ]
    }.each do |reference, (easting, northing)|
      assert_equal reference, GridReference.from_point(bng_point(easting, northing), digits: 4).to_s
    end
  end

  test "from_point is nil for nil" do
    assert_nil GridReference.from_point(nil)
  end

  test "from_point is nil for points outside the grid" do
    assert_nil GridReference.from_point(FACTORY.point(0, 0))
    assert_nil GridReference.from_point(FACTORY.point(2.35, 48.85)) # Paris
    assert_nil GridReference.from_point(FACTORY.point(-6.26, 53.35)) # Dublin
    assert_nil GridReference.from_point(FACTORY.point(-170, 80))
  end

  test "from_point raises ArgumentError for unsupported digits" do
    point = bng_point(425_789.5, 449_678.5)

    [ 2, 3, 5, 7, 12, nil ].each do |digits|
      assert_raises(ArgumentError) { GridReference.from_point(point, digits: digits) }
    end
  end

  # --- to_point ---

  test "to_point returns the centre of the square at each precision" do
    assert_bng 425_500, 449_500, GridReference.parse("SE 25 49").to_point
    assert_bng 425_050, 449_050, GridReference.parse("SE 250 490").to_point
    assert_bng 425_005, 449_005, GridReference.parse("SE 2500 4900").to_point
    assert_bng 425_000.5, 449_000.5, GridReference.parse("SE 25000 49000").to_point
  end

  test "to_point works out the 100km square origin from the letters" do
    {
      "SV 90 10" => [ 90_500, 10_500 ],
      "SE 00 00" => [ 400_500, 400_500 ],
      "TV 00 00" => [ 500_500, 500 ],
      "NA 00 00" => [ 500, 900_500 ],
      "NT 00 00" => [ 300_500, 600_500 ],
      "HP 00 00" => [ 400_500, 1_200_500 ]
    }.each do |reference, (easting, northing)|
      assert_bng easting, northing, GridReference.parse(reference).to_point
    end
  end

  test "to_point returns an FACTORY 4326 point" do
    point = GridReference.parse("SE 250 490").to_point

    assert_equal 4326, point.srid
    assert_in_delta(-1.7, point.x, 0.5)
    assert_in_delta 53.9, point.y, 0.5
  end

  # --- parse ---

  test "parse needs no database query" do
    assert_no_queries do
      assert_equal 6, GridReference.parse("SE 257 496").figures
    end
  end

  test "parse normalizes spaces and lowercase" do
    [ "SE250490", "se250490", "se 250490", "SE 250490", "SE250 490", "  se  250  490  ", "Se 250 490" ].each do |variant|
      assert_equal "SE 250 490", GridReference.parse(variant).to_s, variant
    end
  end

  test "parse is consistent with from_point at every precision" do
    {
      4 => "SE 25 49",
      6 => "SE 257 496",
      8 => "SE 2578 4967",
      10 => "SE 25789 49678"
    }.each do |digits, reference|
      assert_equal reference, GridReference.from_point(GridReference.parse(reference).to_point, digits: digits).to_s
    end
  end

  test "round trip returns the same normalized reference for every Great Britain square" do
    GridReference::GB_SQUARES.each do |letters|
      %w[05 50 95].each do |digits|
        reference = "#{letters} #{digits} #{digits}"
        assert_equal reference, GridReference.from_point(GridReference.parse(reference).to_point, digits: 4).to_s, reference
      end
    end
  end

  test "all squares known to contain places in Great Britain are accepted" do
    # Squares by well-known features: Land's End SW, Scilly SV, Beachy Head TV,
    # Dover TR, Lowestoft TM, Norfolk coast TG, Flamborough TA, Wash TF,
    # Cambridge TL, London TQ, Cape Wrath NC, John o' Groats ND, St Kilda NA,
    # Barra Head NL, Orkney HY, Unst HP, Foula HT, Fair Isle HZ, Isle of Man SC.
    %w[SW SV TV TR TM TG TA TF TL TQ NC ND NA NL HY HP HT HZ SC].each do |letters|
      assert_includes GridReference::GB_SQUARES, letters
    end
  end

  test "parse rejects squares outside the Great Britain list" do
    [ "SA 12 34", "SF 12 34", "WV 12 34", "ZZ 12 34", "TW 12 34", "NQ 12 34", "HL 12 34" ].each do |reference|
      assert_nil GridReference.parse(reference), reference
    end
  end

  test "parse accepts the outlying squares in the Great Britain list" do
    [ "HO 12 34", "NE 12 34", "NP 12 34", "OV 12 34" ].each do |reference|
      assert_not_nil GridReference.parse(reference), reference
    end
  end

  test "parse rejects the letter I and non-letter prefixes" do
    [ "IS 12 34", "SI 12 34", "II 12 34", "1E 12 34", "S1 12 34", "S- 12 34", "123456", "12 34 56" ].each do |reference|
      assert_nil GridReference.parse(reference), reference
    end
  end

  test "parse rejects odd digit counts and unsupported lengths" do
    [ "SE 209 49", "SE 20949", "SE 2 4", "SE 2", "SE 2 49", "SE 123456 123456", "SE 1234567", "SE" ].each do |reference|
      assert_nil GridReference.parse(reference), reference
    end
  end

  test "figures returns how many figures a reference has" do
    { "SE 25 49" => 4, "se257496" => 6, "SE 2578 4967" => 8, "SE 25789 49678" => 10 }.each do |reference, figures|
      assert_equal figures, GridReference.parse(reference).figures, reference
    end
  end

  test "parse returns nil for blank, non-string and garbage input" do
    [ nil, "", "   ", 123, [], "garbage", "SE 12 xx", "SE12a456", "SE 20 49 30 10", "S E 12 34", "SE 12.5 34.5", "SE -12 34", "53.9,-1.5", "ＳＥ ２０ ４９" ].each do |input|
      assert_nil GridReference.parse(input), input.inspect
    end
  end
end
