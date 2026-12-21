import { describe, expect, test } from "bun:test"
import { approachPopupHtml, areaVisibilityFilter, GROUP_SPLIT_ZOOM, gradeColorExpression, gradeStrokeExpression, gradeTextColorExpression, parkingPopupHtml, PARKING_FILTER, PROBLEM_POINT_FILTER } from "map_layers"

const palette = { colors: [["#FFFFFF", ["3", "4"]], ["#00AA00", ["5"]]], unknown: "#999", outline: "#555" }

describe("grade expressions", () => {
  test("colour matches each grade to its palette colour, with a fallback", () => {
    expect(gradeColorExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#FFFFFF", ["5"], "#00AA00", "#999"])
  })

  test("with no palette every dot is the unknown grey", () => {
    expect(gradeColorExpression(null)).toBe("#878A8D")
  })

  test("pale dots get dark labels and an outline", () => {
    expect(gradeTextColorExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#333", "#fff"])
    expect(gradeStrokeExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#555", "rgba(0,0,0,0)"])
  })

  test("a palette with no white needs no outline", () => {
    expect(gradeStrokeExpression({ colors: [["#00AA00", ["5"]]] })).toBe("rgba(0,0,0,0)")
  })
})

// Evaluates the small subset of MapLibre filter expressions areaVisibilityFilter uses
function evaluate(expr, props, zoom) {
  const [op, ...args] = expr
  switch (op) {
    case "any": return args.some(a => evaluate(a, props, zoom))
    case "all": return args.every(a => evaluate(a, props, zoom))
    case "!": return !evaluate(args[0], props, zoom)
    case "has": return args[0] in props
    case "get": return props[args[0]] ?? null
    case "zoom": return zoom
    case "==": return value(args[0], props, zoom) === value(args[1], props, zoom)
    case "<": return value(args[0], props, zoom) < value(args[1], props, zoom)
    case ">=": return value(args[0], props, zoom) >= value(args[1], props, zoom)
  }
  throw new Error(`unexpected ${op}`)
}
const value = (v, props, zoom) => Array.isArray(v) ? evaluate(v, props, zoom) : v

describe("crag group points", () => {
  const filter = areaVisibilityFilter()
  const group = { kind: "group", name: "Bovey Woods" }
  const groupedCrag = { name: "Bearacleave", groupId: 1 }
  const crag = { name: "Hound Tor" }

  test("zoomed out, a group's point stands in for its crags", () => {
    for (const zoom of [8, 10, GROUP_SPLIT_ZOOM - 0.5]) {
      expect(evaluate(filter, group, zoom)).toBe(true)
      expect(evaluate(filter, groupedCrag, zoom)).toBe(false)
      expect(evaluate(filter, crag, zoom)).toBe(true)
    }
  })

  test("from the split zoom, the crags show and the group goes", () => {
    for (const zoom of [GROUP_SPLIT_ZOOM, 14]) {
      expect(evaluate(filter, group, zoom)).toBe(false)
      expect(evaluate(filter, groupedCrag, zoom)).toBe(true)
      expect(evaluate(filter, crag, zoom)).toBe(true)
    }
  })
})

describe("parking", () => {
  test("problem dots leave out parking points, and the parking layer takes only them", () => {
    expect(PROBLEM_POINT_FILTER).toContainEqual(["!", ["has", "kind"]])
    expect(PARKING_FILTER).toContainEqual(["has", "kind"])
  })

  test("popup names the spot, the crags it serves and links to directions", () => {
    const html = parkingPopupHtml({ kind: "parking", parkingName: "Haytor", serves: "Low Man (5 min walk)", gridRef: "SX 758 770",
      directionsUrl: "https://www.google.com/maps/dir/?api=1&destination=50.5,-3.7" })
    expect(html).toContain("Parking: Haytor")
    expect(html).toContain("For Low Man (5 min walk)")
    expect(html).toContain("Grid ref SX 758 770")
    expect(html).toContain('href="https://www.google.com/maps/dir/?api=1&amp;destination=50.5,-3.7"')
  })

  test("admin-entered names are escaped and only Google Maps links are followed", () => {
    const html = parkingPopupHtml({ kind: "parking", parkingName: "<img src=x onerror=alert(1)>", directionsUrl: "javascript:alert(1)" })
    expect(html).not.toContain("<img")
    expect(html).not.toContain("javascript:")
  })
})

describe("approach popup", () => {
  test("says it's a suggestion, not a right of way, with the walking time", () => {
    const html = approachPopupHtml({ kind: "approach", areaName: "Bearacleave", minutes: 10, transport: "walking" })
    expect(html).toContain("Suggested approach to Bearacleave")
    expect(html).toContain("About 10 min walk")
    expect(html).toContain("Not a right of way")
  })

  test("escapes the crag name", () => {
    expect(approachPopupHtml({ areaName: "<b>x</b>", minutes: 5 })).not.toContain("<b>")
  })
})
