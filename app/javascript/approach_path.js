// Approach paths (parking → crag) for the admin approach editor: reading a GPX file,
// thinning a phone track, and measuring it. Coordinates are [lon, lat] throughout.

const EARTH_RADIUS = 6371008.8

// Points from a GPX file: a recorded track, else a planned route, else waypoints.
// Throws if the file isn't GPX or has no points.
export function parseGpx(text) {
  const doc = new DOMParser().parseFromString(text, "application/xml")
  if (doc.getElementsByTagName("parsererror").length) throw new Error("That file isn't GPX.")
  // By local name, so it works with or without the GPX namespace and any prefix
  const all = [...doc.getElementsByTagName("*")]
  for (const tag of ["trkpt", "rtept", "wpt"]) {
    const coords = all.filter(el => (el.localName || el.nodeName).toLowerCase() === tag)
      .map(el => [parseFloat(el.getAttribute("lon")), parseFloat(el.getAttribute("lat"))])
      .filter(([lon, lat]) => Number.isFinite(lon) && Number.isFinite(lat))
    if (coords.length >= 2) return coords
  }
  throw new Error("No track or route found in that GPX file.")
}

export function metresBetween([lon1, lat1], [lon2, lat2]) {
  const rad = Math.PI / 180
  const dLat = (lat2 - lat1) * rad
  const dLon = (lon2 - lon1) * rad
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(dLon / 2) ** 2
  return 2 * EARTH_RADIUS * Math.asin(Math.sqrt(a))
}

export function lengthMetres(coords) {
  let total = 0
  for (let i = 1; i < coords.length; i++) total += metresBetween(coords[i - 1], coords[i])
  return total
}

// Same rounding as PoiRoute#distance_in_minutes: 80 m a minute on foot, 240 by bike;
// 2 minutes when close, else up to the next 5.
export function walkingMinutes(metres, transport = "walking") {
  const n = metres / (transport === "bike" ? 240 : 80)
  if (n <= 2) return 2
  return 5 * Math.ceil(Math.round(n) / 5)
}

// Local flat metres around a reference latitude, good enough over a walk-in
function toXY([lon, lat], lat0) {
  const rad = Math.PI / 180
  return [lon * rad * EARTH_RADIUS * Math.cos(lat0 * rad), lat * rad * EARTH_RADIUS]
}

function distanceToSegment(p, a, b) {
  const [dx, dy] = [b[0] - a[0], b[1] - a[1]]
  const len2 = dx * dx + dy * dy
  const t = len2 ? Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / len2)) : 0
  return Math.hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))
}

// Douglas–Peucker: drops points within `tolerance` metres of the line through their
// neighbours, so a phone track of thousands of points becomes a few dozen to tidy by hand.
export function simplify(coords, tolerance = 3) {
  if (coords.length <= 2) return coords.slice()
  const lat0 = coords[0][1]
  const xy = coords.map(c => toXY(c, lat0))
  const keep = new Array(coords.length).fill(false)
  keep[0] = keep[coords.length - 1] = true
  const stack = [[0, coords.length - 1]]
  while (stack.length) {
    const [first, last] = stack.pop()
    let worst = -1, index = -1
    for (let i = first + 1; i < last; i++) {
      const d = distanceToSegment(xy[i], xy[first], xy[last])
      if (d > worst) { worst = d; index = i }
    }
    if (worst > tolerance) {
      keep[index] = true
      stack.push([first, index], [index, last])
    }
  }
  return coords.filter((_, i) => keep[i])
}

// Where a new point clicked near the line goes: after the start of the nearest segment.
// Returns the index to insert at (1..length-1).
export function insertionIndexOnLine(coords, point) {
  const lat0 = point[1]
  const p = toXY(point, lat0)
  let best = Infinity, index = 1
  for (let i = 1; i < coords.length; i++) {
    const d = distanceToSegment(p, toXY(coords[i - 1], lat0), toXY(coords[i], lat0))
    if (d < best) { best = d; index = i }
  }
  return index
}
