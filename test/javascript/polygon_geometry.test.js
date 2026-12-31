import { describe, expect, test } from "bun:test"
import { crossingEdges, insertionIndex, ringGapMetres } from "polygon_geometry"

const square = [[0, 0], [10, 0], [10, 10], [0, 10]]

describe("crossingEdges", () => {
  test("a simple shape has none", () => {
    expect(crossingEdges(square)).toEqual([])
  })

  test("a bow tie reports both crossing edges", () => {
    // 0→1 runs along the bottom, 1→2 crosses up to the top-left, 2→3 along the top, 3→0 crosses back
    expect(crossingEdges([[0, 0], [10, 0], [0, 10], [10, 10]])).toEqual([1, 3])
  })

  test("triangles and shorter can't cross", () => {
    expect(crossingEdges([[0, 0], [10, 0], [5, 5]])).toEqual([])
  })

  test("edges that only touch at a corner don't count", () => {
    expect(crossingEdges([[0, 0], [10, 0], [10, 10], [5, 0], [0, 10]])).toEqual([])
  })
})

describe("insertionIndex", () => {
  test("goes at the end when that makes no crossing", () => {
    expect(insertionIndex(square.slice(0, 3), [0, 10])).toBe(3)
  })

  test("goes into the nearest edge when the end would make a bow tie", () => {
    // Clicking the bottom-middle last would cross the shape; it belongs between corners 0 and 1
    expect(insertionIndex(square, [5, -1])).toBe(1)
  })

  test("the result never crosses", () => {
    const ring = [...square]
    const point = [5, 11]
    const index = insertionIndex(ring, point)
    ring.splice(index, 0, point)
    expect(crossingEdges(ring)).toEqual([])
  })
})

describe("ringGapMetres", () => {
  const M = 1 / 111_320 // a metre of latitude, in degrees
  const box = (south, height = 5) => [[-3.8, 50.5 + south * M], [-3.7999, 50.5 + south * M], [-3.7999, 50.5 + (south + height) * M], [-3.8, 50.5 + (south + height) * M]]

  test("is the distance across the gap, whichever comes first", () => {
    expect(ringGapMetres(box(0), box(6.5))).toBeCloseTo(1.5, 2)
    expect(ringGapMetres(box(6.5), box(0))).toBeCloseTo(1.5, 2)
  })

  test("is 0 where they touch, even with no corners in common", () => {
    const narrow = [[-3.79997, 50.5 + 5 * M], [-3.79993, 50.5 + 5 * M], [-3.79995, 50.5 + 8 * M]]
    expect(ringGapMetres(box(0), narrow)).toBeCloseTo(0, 3)
  })
})
