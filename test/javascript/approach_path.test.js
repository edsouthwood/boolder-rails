import { describe, expect, test } from "bun:test"
import { insertionIndexOnLine, lengthMetres, metresBetween, parseGpx, simplify, walkingMinutes } from "approach_path"

const gpx = (body) => `<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">${body}</gpx>`

describe("parseGpx", () => {
  test("reads a recorded track as [lon, lat]", () => {
    const text = gpx(`<trk><trkseg><trkpt lat="50.58" lon="-3.79"><ele>300</ele></trkpt><trkpt lat="50.581" lon="-3.791"/></trkseg></trk>`)
    expect(parseGpx(text)).toEqual([[-3.79, 50.58], [-3.791, 50.581]])
  })

  test("falls back to a planned route, then waypoints", () => {
    expect(parseGpx(gpx(`<rte><rtept lat="1" lon="2"/><rtept lat="3" lon="4"/></rte>`))).toEqual([[2, 1], [4, 3]])
    expect(parseGpx(gpx(`<wpt lat="1" lon="2"/><wpt lat="3" lon="4"/>`))).toEqual([[2, 1], [4, 3]])
  })

  test("refuses files with no path in them", () => {
    expect(() => parseGpx(gpx(`<wpt lat="1" lon="2"/>`))).toThrow(/No track/)
    expect(() => parseGpx("not xml <<")).toThrow()
  })
})

describe("measuring", () => {
  test("a hundredth of a degree of latitude is about 1112 m", () => {
    expect(metresBetween([-3.7, 50.6], [-3.7, 50.61])).toBeCloseTo(1112, -1)
    expect(lengthMetres([[-3.7, 50.6], [-3.7, 50.61], [-3.7, 50.6]])).toBeCloseTo(2224, -1)
  })

  test("walking time rounds like the crag page", () => {
    expect(walkingMinutes(100)).toBe(2)
    expect(walkingMinutes(400)).toBe(5)
    expect(walkingMinutes(1200)).toBe(15)
    expect(walkingMinutes(1300)).toBe(20)
    expect(walkingMinutes(2400, "bike")).toBe(10)
  })
})

describe("simplify", () => {
  test("drops points that sit on the line, keeps the corners", () => {
    const straight = Array.from({ length: 50 }, (_, i) => [-3.7 + i * 0.0001, 50.6])
    const corner = [-3.7 + 49 * 0.0001, 50.601]
    const result = simplify([...straight, corner])
    expect(result).toEqual([straight[0], straight[49], corner])
  })

  test("short paths come back as they are", () => {
    expect(simplify([[1, 2], [3, 4]])).toEqual([[1, 2], [3, 4]])
  })
})

describe("insertionIndexOnLine", () => {
  test("puts a point on the nearest segment", () => {
    const line = [[-3.7, 50.6], [-3.69, 50.6], [-3.69, 50.61]]
    expect(insertionIndexOnLine(line, [-3.695, 50.6001])).toBe(1)
    expect(insertionIndexOnLine(line, [-3.6899, 50.605])).toBe(2)
  })
})
