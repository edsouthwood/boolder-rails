require "test_helper"

class CoordinatesTextTest < ActiveSupport::TestCase
  EYELID = [ 50.602916, -3.676116 ].freeze

  def assert_position(expected, text, delta = 1e-6)
    lat, lon = CoordinatesText.parse(text)
    assert_in_delta expected[0], lat, delta, text
    assert_in_delta expected[1], lon, delta, text
  end

  test "reads decimal positions as phones and web maps copy them" do
    [ "50.602916,-3.676116", "50.602916, -3.676116", " 50.602916 -3.676116 ", "50.602916;-3.676116",
      "50.602916N 3.676116W", "50.602916° N, 3.676116° W" ].each { |text| assert_position EYELID, text }
  end

  test "swaps a pair given longitude first" do
    assert_position EYELID, "-3.676116, 50.602916"
  end

  test "reads degrees, minutes and seconds" do
    assert_position [ 50.603167, -3.675833 ], %q(50°36'11.4"N 3°40'33.0"W)
    assert_position [ 50.603167, -3.675833 ], "50°36′11.4″N, 3°40′33.0″W"
  end

  test "reads 8- and 10-figure OS grid references, refusing 100 m squares" do
    assert_position [ 50.6265, -3.8218 ], "SX 7123 8234", 0.001
    assert_position [ 50.6265, -3.8218 ], "sx71238234", 0.001
    assert_position [ 50.6265, -3.8218 ], "SX 71230 82340", 0.001
    error = assert_raises(CoordinatesText::Error) { CoordinatesText.parse("SX 712 823") }
    assert_match "100 m square", error.message
  end

  test "explains what it can't read" do
    [ "", "hello", "50, -3", "Eyelid 50.6, -3.6", "Problem no 3" ].each do |text|
      assert_raises(CoordinatesText::Error, text) { CoordinatesText.parse(text) }
    end
    assert_raises(CoordinatesText::Error) { CoordinatesText.parse("95.1N, 3.2W") }
  end

  test "find gives the position at the end of a line and the name before it" do
    found = CoordinatesText.find("Left of eyelid – 50.602924, -3.676360")
    assert_equal "Left of eyelid", found.before
    assert_in_delta 50.602924, found.lat
    assert_nil CoordinatesText.find("Mega wall")
    assert_nil CoordinatesText.find("Problem no 3")
  end
end
