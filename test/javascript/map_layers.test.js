import { describe, expect, test } from "bun:test"
import { addMapLayers, approachPopupHtml, areaVisibilityFilter, boulderNameFilter, crowdedBoulders, CROWDED_GAP, CROWDED_MIN_PROBLEMS, crowdMarkers, crowdProblems, problemDotFilter, CRAG_HULL_FILTER, GROUP_HULL_FILTER, GROUP_HULL_MAX_ZOOM, GROUP_HULL_MIN_ZOOM, GROUP_SPLIT_ZOOM, POINT_ONLY, shapeShownExpression, gradeColorExpression, gradeStrokeExpression, gradeTextColorExpression, OUTLINE_FILTER, parkingPopupHtml, PARKING_FILTER, PROBLEM_POINT_FILTER, problemLinkHtml, problemListPopupHtml, problemsUnderTap, TAP_RADIUS } from "map_layers"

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
    case "case": return evaluate(args[0], props, zoom) ? value(args[1], props, zoom) : value(args[2], props, zoom)
    case "<=": return value(args[0], props, zoom) <= value(args[1], props, zoom)
    case "geometry-type": return props.$type
    case "match": {
      const input = value(args[0], props, zoom)
      for (let i = 1; i < args.length - 1; i += 2) if ([].concat(args[i]).includes(input)) return value(args[i + 1], props, zoom)
      return value(args[args.length - 1], props, zoom)
    }
    case "step": {
      const input = value(args[0], props, zoom)
      let out = args[1]
      for (let i = 2; i < args.length; i += 2) if (input >= args[i]) out = args[i + 1]
      return value(out, props, zoom)
    }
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

describe("crag hulls", () => {
  const opacity = shapeShownExpression(0.18, 0)

  test("a hull shows from its shapeZoom on, and not before", () => {
    const hull = { kind: "hull", shapeZoom: 14 }
    expect(evaluate(opacity, hull, 13.9)).toBe(0)
    expect(evaluate(opacity, hull, 14)).toBe(0.18)
    expect(evaluate(opacity, hull, 15.5)).toBe(0.18)
  })

  test("a crag's circle fades out as its hull comes in", () => {
    const circle = shapeShownExpression(0, 0.25)
    const crag = { name: "Bonehill", shapeZoom: 13 }
    expect(evaluate(circle, crag, 12.5)).toBe(0.25)
    expect(evaluate(circle, crag, 13)).toBe(0)
  })

  test("without shapeZoom (no hull, or an older cached file) the circle always shows", () => {
    const circle = shapeShownExpression(0, 0.25)
    for (const zoom of [8, 12, 15]) expect(evaluate(circle, { name: "Wraycleave" }, zoom)).toBe(0.25)
  })

  test("hull filters pick their own kind of polygon; circles and labels take points only", () => {
    const point = { $type: "Point", kind: "group" }
    const hull = { $type: "Polygon", kind: "hull" }
    const groupHull = { $type: "MultiPolygon", kind: "groupHull" }
    expect(evaluate(CRAG_HULL_FILTER, hull, 13)).toBe(true)
    expect(evaluate(CRAG_HULL_FILTER, groupHull, 13)).toBe(false)
    expect(evaluate(GROUP_HULL_FILTER, groupHull, 10)).toBe(true)
    expect(evaluate(GROUP_HULL_FILTER, point, 10)).toBe(false)
    expect(evaluate(POINT_ONLY, point, 10)).toBe(true)
    expect(evaluate(POINT_ONLY, hull, 10)).toBe(false)
  })

  test("the area circle and label layers are filtered to points", () => {
    const layers = []
    const map = { addSource() {}, addLayer: l => layers.push(l) }
    addMapLayers(map, { areaLabelsSource: "/area-labels.geojson" })
    for (const id of ["areas-circles", "areas"]) expect(layers.find(l => l.id === id).filter).toContainEqual(POINT_ONLY)
    // Group hulls stay under the crag hulls a little past the split, named once the point goes
    expect(layers.find(l => l.id === "areas-group-hulls").maxzoom).toBe(GROUP_HULL_MAX_ZOOM)
    expect(GROUP_HULL_MAX_ZOOM).toBeGreaterThan(GROUP_SPLIT_ZOOM)
    const names = layers.find(l => l.id === "areas-group-hull-names")
    expect(names.minzoom).toBe(GROUP_SPLIT_ZOOM)
    expect(layers.indexOf(names)).toBeLessThan(layers.findIndex(l => l.id === "areas"))
    expect(layers.find(l => l.id === "areas-group-hulls").minzoom).toBe(GROUP_HULL_MIN_ZOOM)
    expect(layers.find(l => l.id === "areas-hulls").minzoom).toBe(GROUP_SPLIT_ZOOM)
  })
})

describe("tapping overlapping problems", () => {
  // Coordinates are already pixels here
  const project = ([x, y]) => ({ x, y })
  const dot = (id, grade, x, y = 0, name = `P${id}`) => ({ geometry: { coordinates: [x, y] }, properties: { id, name, grade } })
  const order = ["3", "5", "7a"]
  const tap = { x: 0, y: 0 }

  test("lists everything within the tap radius once, easiest first, ungraded last", () => {
    const a = dot(1, "7a", 0), b = dot(2, null, 3), c = dot(3, "3", TAP_RADIUS), far = dot(4, "3", TAP_RADIUS + 1)
    const corner = dot(5, "3", TAP_RADIUS, TAP_RADIUS)
    expect(problemsUnderTap([a], [a, b, c, c, far, corner], tap, project, order).map(p => p.id)).toEqual([3, 1, 2])
  })

  test("a dot on its own stays a single problem", () => {
    expect(problemsUnderTap([dot(1, "5", 0)], [dot(1, "5", 0), dot(2, "5", 40)], tap, project, order).map(p => p.id)).toEqual([1])
  })

  test("a dot that was hit counts even when its centre is outside the radius", () => {
    expect(problemsUnderTap([dot(1, "5", TAP_RADIUS + 2)], [], tap, project, order).map(p => p.id)).toEqual([1])
  })

  test("same grade goes by name", () => {
    const hits = [dot(1, "5", 0, 0, "Wave"), dot(2, "5", 0, 0, "Arête")]
    expect(problemsUnderTap(hits, [], tap, project, order).map(p => p.name)).toEqual(["Arête", "Wave"])
  })

  const wave = { boulderPath: "/dartmoor/bonehill/boulders#boulder-50", onBoulder: "The Wave", boulderProblemCount: 31 }
  const popup = problems => {
    const el = document.createElement("div")
    el.innerHTML = problemListPopupHtml(problems, { viewportHash: "19/50.5/-3.7", palette })
    return el
  }

  test("the popup links each problem with the map view, and the boulder once", () => {
    const el = popup([
      { id: 1, name: "Hanging Crack", grade: "5", path: "/dartmoor/bonehill/1", ...wave },
      { id: 2, name: "The Wave", grade: "7a", path: "/dartmoor/bonehill/2", ...wave },
    ])
    expect([...el.querySelectorAll("a")].map(a => [a.getAttribute("href"), a.textContent])).toEqual([
      ["/dartmoor/bonehill/1#map=19/50.5/-3.7", "Hanging Crack"],
      ["/dartmoor/bonehill/2#map=19/50.5/-3.7", "The Wave"],
      ["/dartmoor/bonehill/boulders#boulder-50", "All 31 problems on The Wave"],
    ])
    expect(el.textContent).toContain("2 problems here")
    expect(el.textContent).toContain("7A")
  })

  test("two boulders get a link each, an unnamed one is 'this boulder'", () => {
    const el = popup([
      { id: 1, name: "A", path: "/1", ...wave },
      { id: 2, name: "B", path: "/2", boulderPath: "/b#boulder-2", boulderProblemCount: 1 },
    ])
    expect([...el.querySelectorAll("a:not([data-problem-path])")].map(a => a.textContent)).toEqual(["All 31 problems on The Wave", "1 problem on this boulder"])
  })

  test("map data saved before boulder links still lists the problems", () => {
    const el = popup([{ id: 1, name: "A", path: "/1" }, { id: 2, name: "B", path: "/2" }])
    expect(el.querySelectorAll("a").length).toBe(2)
  })

  test("names are escaped", () => {
    expect(problemLinkHtml({ path: "/1", grade: "5" }, "<img src=x>", "1/2/3")).toContain("&lt;img src=x&gt;")
    expect(popup([{ id: 1, name: "A", path: "/1", ...wave, onBoulder: "<img src=x>" }]).querySelector("img")).toBeNull()
  })
})

describe("crowded boulders", () => {
  const METRE = 1 / 111_200 // of latitude
  const boulder = (n, gap, { id = 50, first = 1, name = "The Wave" } = {}) => Array.from({ length: n }, (_, i) => ({
    type: "Feature",
    geometry: { type: "Point", coordinates: [-3.79, 50.58 + i * gap * METRE] },
    properties: { id: first + i, name: `P${i}`, grade: i % 2 ? "5" : "7a", boulderPath: `/b#boulder-${id}`, onBoulder: name },
  }))
  const tight = CROWDED_GAP / 2

  test("needs both many problems and dots that touch", () => {
    expect(crowdedBoulders(boulder(CROWDED_MIN_PROBLEMS, tight)).length).toBe(1)
    expect(crowdedBoulders(boulder(CROWDED_MIN_PROBLEMS - 1, tight))).toEqual([])
    expect(crowdedBoulders(boulder(30, CROWDED_GAP * 2))).toEqual([])
  })

  test("outlines, parking and problems saved without a boulder are ignored", () => {
    const bare = boulder(12, tight).map(f => ({ ...f, properties: { id: f.properties.id } }))
    const parking = boulder(12, tight).map(f => ({ ...f, properties: { ...f.properties, kind: "parking" } }))
    const outline = { type: "Feature", geometry: { type: "Polygon", coordinates: [] }, properties: { boulderId: 50 } }
    expect(crowdedBoulders([...bare, ...parking, outline])).toEqual([])
  })

  test("one misplaced pin doesn't move the marker", () => {
    const dots = boulder(11, tight)
    const before = crowdedBoulders(dots)[0].coordinates
    dots[10].geometry.coordinates = [-3.70, 50.60]
    expect(crowdedBoulders(dots)[0].coordinates).toEqual(before)
  })

  test("the count and the list follow the grade filter, and no matches means no marker", () => {
    const crowds = crowdedBoulders(boulder(11, tight))
    const counts = grades => crowdMarkers(crowds, grades).features.map(f => f.properties.count)
    expect(counts(null)).toEqual([11])
    expect(counts(["5"])).toEqual([5])
    expect(counts(["3"])).toEqual([])
    expect(crowdProblems(crowds[0], null, ["5", "7a"]).map(p => p.grade)).toEqual([...Array(5).fill("5"), ...Array(6).fill("7a")])
  })

  test("its dots are hidden, except one someone asked to see", () => {
    const crowds = crowdedBoulders(boulder(10, tight))
    const hidden = filter => filter.at(-1)[1][2][1]
    expect(hidden(problemDotFilter(crowds, null))).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
    expect(hidden(problemDotFilter(crowds, null, 3))).not.toContain(3)
    expect(problemDotFilter([], null)).toEqual(PROBLEM_POINT_FILTER)
    expect(problemDotFilter([], ["5"])).toContainEqual(["match", ["get", "grade"], ["5"], true, false])
  })

  test("its outline's name goes, since the marker has it; an unnamed one changes nothing", () => {
    expect(boulderNameFilter(crowdedBoulders(boulder(10, tight))).at(-1)).toEqual(["!", ["in", ["get", "boulderId"], ["literal", [50]]]])
    expect(boulderNameFilter(crowdedBoulders(boulder(10, tight, { name: null })))).toEqual(boulderNameFilter([]))
  })
})

test("a rock's faces aren't outlined, only its joined-up shape, but they keep their names", () => {
  expect(OUTLINE_FILTER).toContainEqual(["!", ["has", "rockId"]])
  expect(JSON.stringify(boulderNameFilter([]))).not.toContain("rockId")
})
