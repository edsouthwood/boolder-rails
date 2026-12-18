# Ported from bldr (https://github.com/davepwsmith/bldr, app/models/grid_reference.rb),
# MIT licence, copyright (c) Dave Smith. See CREDITS.md. Changed: RGEO_FACTORY -> FACTORY.
#
# An Ordnance Survey National Grid reference such as "SE 209 498", convertible
# to and from WGS84 points (SRID 4326, as stored).
#
#   reference = GridReference.parse("se209498") # nil if invalid
#   reference.figures  # => 6
#   reference.to_s     # => "SE 209 498"
#   reference.to_point # => the point at the centre of the square
#
# Accuracy: PostGIS transforms 4326 <-> 27700 using whichever method PROJ has
# available. Without the OSTN15 grid-shift file this is accurate to a few
# metres, which is fine for references at 10m or coarser. If the grid file is
# installed, PROJ uses it automatically, with no change needed here.
#
# Each conversion is a single query, intended for one-off per-record use
# (display, import) rather than rendering many points on a map. Parsing and
# reading the figures don't touch the database.
class GridReference
  METRIC_SRID = 27700

  # Letters used by the grid: A-Z without I (25 letters, 5x5 squares).
  LETTERS = ("A".."Z").to_a - [ "I" ]

  # The 100km squares we accept: Great Britain and its islands, plus the Isle
  # of Man, which the National Grid also covers. Anything else is rejected,
  # including squares that belong to other grids (e.g. WV for the Channel
  # Islands, or the Irish grid). Listed by 500km square.
  GB_SQUARES = %w[
    HO HP HT HU HW HX HY HZ
    NA NB NC ND NE NF NG NH NJ NK NL NM NN NO NP NR NS NT NU NW NX NY NZ
    OV
    SC SD SE SH SJ SK SM SN SO SP SR SS ST SU SV SW SX SY SZ
    TA TF TG TL TM TQ TR TV
  ].freeze

  DIGIT_OPTIONS = [ 4, 6, 8, 10 ].freeze

  # A 10m square is the coarsest reference we treat as an exact pin.
  MIN_EXACT_FIGURES = 8

  # Rough lat/lon bounds of the grid area, to avoid asking PROJ to transform
  # wildly distant points (which can error).
  LON_RANGE = (-10.0..4.0)
  LAT_RANGE = (49.0..62.0)

  REFERENCE_PATTERN = /\A\s*([A-Za-z]{2})\s*(\d+)(?:\s+(\d+))?\s*\z/

  private_class_method :new

  # Returns a GridReference, or nil if the string isn't a valid one.
  def self.parse(string)
    return nil unless string.is_a?(String)

    match = REFERENCE_PATTERN.match(string)
    return nil unless match

    square = match[1].upcase
    return nil unless GB_SQUARES.include?(square)

    east, north = split_digits(match[2], match[3])
    new(square, east, north) if east
  end

  # Returns the GridReference with +digits+ total figures (4, 6, 8 or 10) that
  # contains the point, or nil if the point is missing or outside the grid
  # squares of Great Britain. Digits are truncated, not rounded, as is the OS
  # convention.
  def self.from_point(point, digits: 6)
    raise ArgumentError, "digits must be one of #{DIGIT_OPTIONS.join(', ')}" unless DIGIT_OPTIONS.include?(digits)
    return nil if point.nil?

    lon = point.x.to_f
    lat = point.y.to_f
    return nil unless LON_RANGE.cover?(lon) && LAT_RANGE.cover?(lat)

    easting, northing = transform(lon, lat, from: 4326, to: METRIC_SRID)
    return nil if easting.negative? || northing.negative?

    square = square_letters(easting.floor / 100_000, northing.floor / 100_000)
    return nil unless square

    per_axis = digits / 2
    step = 10**(5 - per_axis)
    east = (easting.floor % 100_000) / step
    north = (northing.floor % 100_000) / step
    new(square, east.to_s.rjust(per_axis, "0"), north.to_s.rjust(per_axis, "0"))
  end

  def self.transform(x, y, from:, to:)
    ActiveRecord::Base.connection.select_rows(
      ActiveRecord::Base.sanitize_sql([
        "SELECT ST_X(g), ST_Y(g) FROM (SELECT ST_Transform(ST_SetSRID(ST_MakePoint(?, ?), #{from.to_i}), #{to.to_i}) AS g) t",
        x, y
      ])
    ).first.map(&:to_f)
  end

  # Splits the digit groups into equal easting/northing halves of 2-5 figures,
  # or returns nil. Accepts "209498" as well as "209 498".
  def self.split_digits(first, second)
    if second
      return nil unless first.length == second.length

      east, north = first, second
    else
      return nil unless first.length.even?

      east, north = first[0, first.length / 2], first[(first.length / 2)..]
    end
    return nil unless DIGIT_OPTIONS.include?(east.length * 2)

    [ east, north ]
  end
  private_class_method :split_digits

  # Letters of the square whose south-west corner is at +east+, +north+ (in
  # 100km units); nil when outside the Great Britain squares.
  def self.square_letters(east, north)
    return nil unless (0..6).cover?(east) && (0..12).cover?(north)

    row = 19 - north
    first = (row / 5) * 5 + (east / 5 + 2)
    second = (row % 5) * 5 + (east % 5)
    letters = "#{LETTERS[first]}#{LETTERS[second]}"
    letters if GB_SQUARES.include?(letters)
  end
  private_class_method :square_letters

  def initialize(square, east_digits, north_digits)
    @square = square
    @east_digits = east_digits
    @north_digits = north_digits
  end

  def figures
    @east_digits.length * 2
  end

  def to_s
    "#{@square} #{@east_digits} #{@north_digits}"
  end

  # An FACTORY 4326 point at the centre of the square.
  def to_point
    step = 10**(5 - @east_digits.length)
    origin_east, origin_north = square_origin
    easting = origin_east * 100_000 + @east_digits.to_i * step + step / 2.0
    northing = origin_north * 100_000 + @north_digits.to_i * step + step / 2.0

    lon, lat = self.class.transform(easting, northing, from: METRIC_SRID, to: 4326)
    FACTORY.point(lon, lat)
  end

  private

  # Easting/northing of the square's south-west corner, in 100km units.
  def square_origin
    first = LETTERS.index(@square[0])
    second = LETTERS.index(@square[1])

    [ ((first % 5) - 2) * 5 + (second % 5), (19 - (first / 5) * 5) - (second / 5) ]
  end
end
