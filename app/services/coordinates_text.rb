# Reads a position typed or pasted by a person: what a phone or a web map gives when you copy
# a spot, or an OS grid reference.
#
#   "50.603153,-3.675835"            decimal, as Google Maps copies it (also with a space, or a space only)
#   "50.603153N 3.675835W"           decimal with compass letters
#   "50°36'11.4\"N 3°40'33.0\"W"     degrees, minutes, seconds
#   "SX 7123 8234"                   OS grid reference, 8 or 10 figures (a 6-figure one is a 100 m square)
#
# Decimal pairs the wrong way round are swapped: everywhere this site covers (Great Britain),
# the latitude (49–61) is bigger than the longitude (-8 to 2), so the bigger number is the latitude.
module CoordinatesText
  Found = Data.define(:lat, :lon, :before)

  class Error < StandardError; end

  NUMBER = /[-+]?\d{1,3}\.\d+/
  DECIMAL = /(?<a>#{NUMBER})\s*°?\s*(?<ah>[NSns])?\s*(?:[,;]\s*|\s+)(?<b>#{NUMBER})\s*°?\s*(?<bh>[EWew])?\s*\z/
  # Ruby drops numbered groups from a pattern with named ones, so every group here has a name
  DMS = /(?<latd>\d{1,3})\s*°\s*(?<latm>\d{1,2})\s*['′’]\s*(?<lats>\d{1,2}(?:\.\d+)?)\s*(?:"|″|”|'')\s*(?<lath>[NSns])\s*,?\s*
         (?<lond>\d{1,3})\s*°\s*(?<lonm>\d{1,2})\s*['′’]\s*(?<lons>\d{1,2}(?:\.\d+)?)\s*(?:"|″|”|'')\s*(?<lonh>[EWew])\s*\z/x
  # Two letters and an even number of figures, so a name like "Problem no 3" isn't mistaken for one
  GRID = /(?<grid>\b[A-Za-z]{2}\s*(?:\d{2,5}\s+\d{2,5}|\d{4}|\d{6}|\d{8}|\d{10}))\s*\z/

  # [lat, lon] from text that is only a position; raises Error saying what's wrong otherwise
  def self.parse(text)
    text = text.to_s.strip
    raise Error, "Paste or type a position, e.g. 50.603153, -3.675835" if text.empty?

    found = find(text)
    raise Error, "That isn't a position this understands. Try 50.603153, -3.675835 or SX 7123 8234." if found.nil? || found.before.present?

    [ found.lat, found.lon ]
  end

  # The position at the end of a line, with the text before it (a name, in a pasted list); nil if none
  def self.find(line)
    line = line.to_s.strip
    if (match = DMS.match(line))
      lat = dms(match[:latd], match[:latm], match[:lats], match[:lath])
      lon = dms(match[:lond], match[:lonm], match[:lons], match[:lonh])
    elsif (match = DECIMAL.match(line))
      lat, lon = decimal(match)
    elsif (match = GRID.match(line))
      lat, lon = grid(match[:grid])
    else
      return nil
    end
    raise Error, "#{lat.round(6)}, #{lon.round(6)} isn't a position on Earth" if lat.abs > 90 || lon.abs > 180

    Found.new(lat: lat, lon: lon, before: line[0...match.begin(0)].strip.sub(/[\s,;:–-]+\z/, ""))
  end

  def self.dms(degrees, minutes, seconds, hemisphere)
    value = degrees.to_f + minutes.to_f / 60 + seconds.to_f / 3600
    hemisphere.upcase.in?(%w[S W]) ? -value : value
  end

  def self.decimal(match)
    a = match[:a].to_f
    b = match[:b].to_f
    if match[:ah] || match[:bh]
      a = -a.abs if match[:ah]&.upcase == "S"
      b = -b.abs if match[:bh]&.upcase == "W"
      [ a, b ]
    elsif a.abs < b.abs
      [ b, a ]
    else
      [ a, b ]
    end
  end

  def self.grid(text)
    reference = GridReference.parse(text.gsub(/\s+/, " ").sub(/\A([A-Za-z]{2})(\d)/, '\1 \2'))
    raise Error, "#{text.squish} isn't an OS grid reference" if reference.nil?
    if reference.figures < GridReference::MIN_EXACT_FIGURES
      raise Error, "#{reference} is a 100 m square: give 8 figures (e.g. SX 7123 8234) or a GPS position"
    end

    point = reference.to_point
    [ point.y, point.x ]
  end
end
