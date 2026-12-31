// Sources and layers of the public map (mapbox_controller.js): problems, boulders,
// circuits, POIs, areas, and the mapping requests shown in contribute mode.
// The grade palette comes from ProblemsHelper#grade_colors_json.
// MapLibre ["match", ["get","grade"], grades, color, ..., fallback]
export function gradeColorExpression(palette) {
  palette = palette || {}
  const pairs = palette.colors || []
  if (!pairs.length) return palette.unknown || "#878A8D"
  return ["match", ["get", "grade"],
    ...pairs.flatMap(([color, grades]) => [grades, color]),
    palette.unknown || "#878A8D"]
}

// Circuit-number labels sit on the grade-coloured dot, so they take the same
// dark-on-pale treatment as ProblemsHelper#grade_text_color.
export function gradeTextColorExpression(palette) {
  palette = palette || {}
  const pale = (palette.colors || [])
    .filter(([color]) => color.toUpperCase() === "#FFFFFF")
    .flatMap(([, grades]) => grades)
  if (!pale.length) return "#fff"
  return ["match", ["get", "grade"], pale, "#333", "#fff"]
}

// Pale dots get an outline so they stay visible against the base map.
export function gradeStrokeExpression(palette) {
  palette = palette || {}
  const pale = (palette.colors || [])
    .filter(([color]) => color.toUpperCase() === "#FFFFFF")
    .flatMap(([, grades]) => grades)
  if (!pale.length) return "rgba(0,0,0,0)"
  return ["match", ["get", "grade"], pale, palette.outline || "#888", "rgba(0,0,0,0)"]
}

// Zoom from which a crag group's point gives way to its crags (the group's map link
// opens at this zoom too: MapController, minZoom 12)
export const GROUP_SPLIT_ZOOM = 12

// Which area-label points show: below GROUP_SPLIT_ZOOM a group's point stands in for its
// crags; from it the crags show and the group's point goes. Ungrouped crags always show.
export function areaVisibilityFilter(splitZoom = GROUP_SPLIT_ZOOM) {
  const isGroup = ['==', ['get', 'kind'], 'group']
  return ['any',
    ['all', isGroup, ['<', ['zoom'], splitZoom]],
    ['all', ['!', isGroup], ['any', ['!', ['has', 'groupId']], ['>=', ['zoom'], splitZoom]]],
  ]
}

// Area-label features are points (labels, circles, search) plus hull polygons
// (AreaLabelsController, CragHulls): kind "hull" per crag, "groupHull" per crag group
export const POINT_ONLY = ['==', ['geometry-type'], 'Point']
const POLYGONS = ['match', ['geometry-type'], ['Polygon', 'MultiPolygon'], true, false]
export const CRAG_HULL_FILTER = ['all', POLYGONS, ['==', ['get', 'kind'], 'hull']]
// Group hulls cover ground between crags, so they only show from here (AreaLabelsController)
export const GROUP_HULL_MIN_ZOOM = 10
// ...and stay under the crag hulls a little past the split, then go (it's open moor by then)
export const GROUP_HULL_MAX_ZOOM = 14
export const GROUP_HULL_FILTER = ['all', POLYGONS, ['==', ['get', 'kind'], 'groupHull']]

// `shown` from a feature's shapeZoom (the zoom its hull is big enough to see), `hidden` before
// it. Feature data can't sit inside ['zoom'] in MapLibre, so this steps through whole zooms.
// No shapeZoom (no hull, or a phone's older cached file) means `hidden` at every zoom.
export function shapeShownExpression(shown, hidden, fromZoom = 8, toZoom = 15) {
  const at = z => ['case', ['all', ['has', 'shapeZoom'], ['<=', ['get', 'shapeZoom'], z]], shown, hidden]
  const steps = ['step', ['zoom'], at(fromZoom)]
  for (let z = fromZoom + 1; z <= toZoom; z++) steps.push(z, at(z))
  return steps
}

// Problem dots: points in map-data that aren't parking (parking features carry `kind`)
export const PROBLEM_POINT_FILTER = ['all', ['==', ['geometry-type'], 'Point'], ['!', ['has', 'kind']]]
export const PARKING_FILTER = ['all', ['==', ['geometry-type'], 'Point'], ['has', 'kind']]
// Parking shows from here (the same zoom crag groups split into their crags)
export const PARKING_MIN_ZOOM = 12
export const APPROACH_FILTER = ['==', ['get', 'kind'], 'approach']
export const APPROACH_MIN_ZOOM = 13

function escapeHtml(text) {
  return String(text ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])
}

// Popup for a parking point (MapDataController#parking_features). Names come from admins,
// so everything is escaped; the directions link only ever points at Google Maps.
export function parkingPopupHtml(props) {
  const label = props.kind === "train_station" ? "Train station" : "Parking"
  const lines = [`<div class="font-semibold">${label}${props.parkingName ? `: ${escapeHtml(props.parkingName)}` : ""}</div>`]
  if (props.serves) lines.push(`<div>For ${escapeHtml(props.serves)}</div>`)
  if (props.gridRef) lines.push(`<div class="text-gray-500">Grid ref ${escapeHtml(props.gridRef)}</div>`)
  if (/^https:\/\/www\.google\.com\/maps\//.test(props.directionsUrl || "")) {
    lines.push(`<a href="${escapeHtml(props.directionsUrl)}" target="_blank" rel="noopener">Directions</a>`)
  }
  return lines.join("")
}

// Popup for a suggested approach line. Worded so nobody takes it for a right of way.
export function approachPopupHtml(props) {
  const minutes = Number(props.minutes)
  const how = props.transport === "bike" ? "by bike" : "walk"
  return [
    `<div class="font-semibold">Suggested approach${props.areaName ? ` to ${escapeHtml(props.areaName)}` : ""}</div>`,
    Number.isFinite(minutes) && minutes > 0 ? `<div>About ${minutes} min ${how}</div>` : "",
    `<div class="text-gray-500 mt-1">Not a right of way. Respect access and follow signs on the ground.</div>`
  ].join("")
}

// How far from a tap (in pixels) a problem's dot can be and still count as under the finger
export const TAP_RADIUS = 14

// The problems a tap could have meant: the dots it hit, plus any centred within TAP_RADIUS.
// hits and nearby are rendered features (nearby from a box around the tap, so it can hold
// dots that are too far off, and the same dot twice from neighbouring tiles). Easiest first
// (gradeOrder: stored grades in order), ungraded last. point: { x, y }; project: lngLat → { x, y }
export function problemsUnderTap(hits, nearby, point, project, gradeOrder = []) {
  const close = nearby.filter(feature => {
    const { x, y } = project(feature.geometry.coordinates)
    return Math.hypot(x - point.x, y - point.y) <= TAP_RADIUS
  })
  const byId = new Map([...hits, ...close].map(feature => [feature.properties.id, feature.properties]))
  return easiestFirst([...byId.values()], gradeOrder)
}

function easiestFirst(problems, gradeOrder) {
  const rank = problem => {
    const index = gradeOrder.indexOf(problem.grade)
    return index === -1 ? gradeOrder.length : index
  }
  return [...problems].sort((a, b) => rank(a) - rank(b) || String(a.name ?? "").localeCompare(String(b.name ?? "")))
}

// A boulder is crowded when it has this many problems and they're packed so tightly that a
// typical dot touches, or all but touches, its neighbour (metres) even at zoom 20. Count alone isn't enough: some
// "boulders" are 60 m slopes whose 25 dots are easy to tell apart.
export const CROWDED_MIN_PROBLEMS = 10
export const CROWDED_GAP = 0.75

const median = values => [...values].sort((a, b) => a - b)[Math.floor(values.length / 2)]

function metresBetween([lonA, latA], [lonB, latB]) {
  const perDegree = 111_200
  return Math.hypot((lonA - lonB) * perDegree * Math.cos(latA * Math.PI / 180), (latA - latB) * perDegree)
}

// The boulders whose dots give way to one marker with a count: { boulderPath, name,
// coordinates, problems }. Works on map-data features; problems saved offline before they
// carried a boulderPath just keep their dots. The marker sits at the middle of the problems
// (median, so one misplaced pin doesn't drag it), which is the side people climb on.
export function crowdedBoulders(features) {
  const byBoulder = new Map()
  for (const feature of features) {
    const { boulderPath, kind } = feature.properties || {}
    if (feature.geometry?.type !== "Point" || kind || !boulderPath) continue
    if (!byBoulder.has(boulderPath)) byBoulder.set(boulderPath, [])
    byBoulder.get(boulderPath).push(feature)
  }
  return [...byBoulder].flatMap(([boulderPath, dots]) => {
    if (dots.length < CROWDED_MIN_PROBLEMS) return []
    const points = dots.map(dot => dot.geometry.coordinates)
    const gaps = points.map((a, i) => Math.min(...points.filter((_, j) => j !== i).map(b => metresBetween(a, b))))
    if (median(gaps) >= CROWDED_GAP) return []
    return [{
      boulderPath,
      name: dots[0].properties.onBoulder,
      coordinates: [median(points.map(([lon]) => lon)), median(points.map(([, lat]) => lat))],
      problems: dots.map(dot => dot.properties),
    }]
  })
}

// A crowded boulder's problems that pass the grade filter (grades: null for no filter)
export function crowdProblems(crowd, grades, gradeOrder = []) {
  return easiestFirst(crowd.problems.filter(problem => !grades || grades.includes(problem.grade)), gradeOrder)
}

// GeoJSON for the markers. The count follows the grade filter; no matches, no marker.
export function crowdMarkers(crowds, grades) {
  const features = crowds.flatMap(crowd => {
    const count = crowdProblems(crowd, grades).length
    if (!count) return []
    return [{
      type: "Feature",
      geometry: { type: "Point", coordinates: crowd.coordinates },
      properties: { boulderPath: crowd.boulderPath, count, label: crowd.name || "" },
    }]
  })
  return { type: "FeatureCollection", features }
}

// Which problems get their own dot: those passing the grade filter and not behind a marker.
// revealId: a problem someone asked to see (search, "See on the map"), shown regardless
export function problemDotFilter(crowds, grades, revealId = null) {
  const hidden = crowds.flatMap(crowd => crowd.problems.map(problem => problem.id)).filter(id => id !== revealId)
  const filter = [...PROBLEM_POINT_FILTER]
  if (grades) filter.push(["match", ["get", "grade"], grades, true, false])
  if (hidden.length) filter.push(["!", ["in", ["get", "id"], ["literal", hidden]]])
  return filter
}

// Outlines to draw. A face of a bigger rock (rockId) isn't: the rock's joined-up shape
// (kind "rock") is in the data as well. Faces still give their names.
export const OUTLINE_FILTER = ['all', ['match', ['geometry-type'], ['Polygon'], true, false], ['!', ['has', 'rockId']]]

const BOULDER_NAME_FILTER = ['all', ['match', ['geometry-type'], ['Polygon'], true, false], ['has', 'boulderName']]

// A crowded boulder's marker carries its name, so its outline doesn't repeat it
export function boulderNameFilter(crowds) {
  const ids = crowds.filter(crowd => crowd.name).map(crowd => Number(crowd.boulderPath.match(/#boulder-(\d+)$/)?.[1])).filter(Boolean)
  return ids.length ? [...BOULDER_NAME_FILTER, ["!", ["in", ["get", "boulderId"], ["literal", ids]]]] : BOULDER_NAME_FILTER
}

// One problem in a map popup: a link to its page, carrying the map view (viewportHash) so the
// page can offer "Back to the map", then its grade
export function problemLinkHtml(problem, name, viewportHash) {
  const path = escapeHtml(problem.path)
  return `<a href="${path}#map=${escapeHtml(viewportHash)}" data-problem-path="${path}">${escapeHtml(name)}</a>` +
         `<span class="text-gray-400 ml-1">${escapeHtml((problem.grade || "").toUpperCase())}</span>`
}

function gradeDotHtml(grade, palette) {
  const color = (palette.colors || []).find(([, grades]) => grades.includes(grade))?.[0] || palette.unknown || "#878A8D"
  const outline = color.toUpperCase() === "#FFFFFF" ? `;box-shadow:inset 0 0 0 1px ${palette.outline || "#888"}` : ""
  return `<span class="inline-block h-3 w-3 shrink-0 rounded-full" style="background-color:${color}${outline}" aria-hidden="true"></span>`
}

// Popup for a tap on several overlapping problems: all of them, then a link to each boulder
// they're on (its section of the area's boulders page). A boulder whose problems are all in
// the list already still gets its link: that's where the photos are.
export function problemListPopupHtml(problems, { viewportHash, palette, nameFor = problem => problem.name }) {
  const rows = problems.map(problem =>
    `<li class="flex items-center gap-2 py-1.5">${gradeDotHtml(problem.grade, palette || {})}<span>${problemLinkHtml(problem, nameFor(problem), viewportHash)}</span></li>`)
  const boulders = new Map(problems.filter(problem => problem.boulderPath).map(problem => [problem.boulderPath, problem]))
  const links = [...boulders.values()].map(({ boulderPath, onBoulder, boulderProblemCount: count }) => {
    const problemsOn = count === 1 ? "1 problem" : `All ${Number(count)} problems`
    return `<div class="py-1"><a href="${escapeHtml(boulderPath)}">${problemsOn} on ${onBoulder ? escapeHtml(onBoulder) : "this boulder"}</a></div>`
  })
  // max-h-52 is six and a half rows, so a cut-off row shows there's more to scroll to
  return `<div class="font-semibold">${problems.length} problems here</div>` +
         `<ul class="mt-1 max-h-52 overflow-y-auto overscroll-contain pr-2">${rows.join("")}</ul>` +
         (links.length ? `<div class="mt-1 border-t border-gray-200 pt-1">${links.join("")}</div>` : "")
}

// options: { mapDataSource, areaLabelsSource, contributeSource, contribute, gradeColors }
export function addMapLayers(map, options) {
  const palette = options.gradeColors
  if (options.mapDataSource) {
    map.addSource('problems', {
      type: 'geojson',
      data: options.mapDataSource,
      promoteId: "id"
    });
  }

  // SUGGESTED APPROACHES (first, so boulders and problems draw over them)
  if (options.mapDataSource) {
    map.addLayer({
      'id': 'approaches',
      'type': 'line',
      'source': 'problems',
      'minzoom': APPROACH_MIN_ZOOM,
      'layout': { 'line-cap': 'round', 'line-join': 'round' },
      'paint': {
        'line-color': '#33393D',
        'line-width': ['interpolate', ['linear'], ['zoom'], 13, 2, 18, 4],
        'line-dasharray': [2, 1.5],
        'line-opacity': 0.85,
      },
      filter: APPROACH_FILTER,
    });
    // Wide and invisible, so the line is easy to tap
    map.addLayer({
      'id': 'approaches-hit',
      'type': 'line',
      'source': 'problems',
      'minzoom': APPROACH_MIN_ZOOM,
      'paint': { 'line-color': '#000', 'line-opacity': 0, 'line-width': 16 },
      filter: APPROACH_FILTER,
    });
  }

  // BOULDER OUTLINES (added before problems so circles appear on top)
  if (options.mapDataSource) {
    map.addLayer({
      'id': 'boulders',
      'type': 'fill',
      'source': 'problems',
      'minzoom': 16,
      'paint': {
        'fill-color': '#888',
        'fill-opacity': 1,
      },
      filter: OUTLINE_FILTER,
    });

    map.addLayer({
      'id': 'boulders-outline',
      'type': 'line',
      'source': 'problems',
      'minzoom': 16,
      'paint': {
        'line-color': '#555',
        'line-width': 1.5,
      },
      filter: OUTLINE_FILTER,
    });

    // Boulder names when zoomed right in. Added below the problem layers, so problem grade
    // labels win any overlap and a name gives way rather than hiding a problem.
    map.addLayer({
      'id': 'boulder-names',
      'type': 'symbol',
      'source': 'problems',
      'minzoom': 18,
      'filter': BOULDER_NAME_FILTER,
      'layout': {
        'text-field': ['get', 'boulderName'],
        'text-font': ['Noto Sans Bold'],
        'text-size': ['interpolate', ['linear'], ['zoom'], 18, 11, 21, 14],
        'text-max-width': 8,
        'text-optional': true,
      },
      'paint': {
        'text-color': '#222',
        'text-halo-color': '#fff',
        'text-halo-width': 1.5,
      },
    });
  }

  if(true) {
  map.addLayer({
    'id': 'problems',
    'type': 'circle',
    'source': 'problems',
    'minzoom': 15,
    'layout': {
      'visibility': 'visible',
      'circle-sort-key': 
        [
          "case",
          ["has", "circuitId"],
          2,
          1
        ]
    },
    'paint': {
      'circle-radius': 
        [
          "interpolate",
          ["linear"],
          ["zoom"],
          15,
          2,
          18,
          4,
          22,
          [
            "case",
            ["has", "circuitNumber"],
            16,
            10
          ]
        ]
      ,
      'circle-color': gradeColorExpression(palette),
      'circle-stroke-width': 1,
      'circle-stroke-color': gradeStrokeExpression(palette),
      'circle-opacity': 
      [
        "interpolate",
        ["linear"],
        ["zoom"],
        14.5,
        0,
        15,
        1
      ]
    },
    filter: PROBLEM_POINT_FILTER,
  });

  map.addLayer({
    'id': 'problems-texts',
    'type': 'symbol',
    'source': 'problems',
    'minzoom': 19,
    'layout': {
      'visibility': 'visible',
      'text-allow-overlap': true,
      // OpenFreeMap only serves Noto Sans glyphs; the MapLibre default
      // ("Open Sans Regular,Arial Unicode MS Regular") 404s and renders nothing.
      'text-font': ['Noto Sans Regular'],
      'text-field': [
        "to-string",
        ["get", "circuitNumber"]
      ],
      'text-size': [
        "interpolate",
        ["linear"],
        ["zoom"],
        19,
        10,
        22,
        20
      ],
    },
    'paint': {
      'text-color': gradeTextColorExpression(palette),
    },
    filter: PROBLEM_POINT_FILTER,
  });
  } // end problems block

  // CROWDED BOULDERS: one marker with a count in place of their dots (crowdMarkers)
  if (options.mapDataSource) {
    map.addSource('crowds', { type: 'geojson', data: crowdMarkers([], null) });
    map.addLayer({
      'id': 'crowds',
      'type': 'circle',
      'source': 'crowds',
      'minzoom': 15,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 15, 6, 17, 9, 18, 13, 22, 20],
        'circle-color': '#fff',
        'circle-stroke-color': '#33393D',
        'circle-stroke-width': ['interpolate', ['linear'], ['zoom'], 15, 1, 17, 1.5, 18, 3],
      },
    });
    map.addLayer({
      'id': 'crowds-counts',
      'type': 'symbol',
      'source': 'crowds',
      'minzoom': 15,
      'layout': {
        'text-allow-overlap': true,
        'text-font': ['Noto Sans Bold'],
        'text-field': ['to-string', ['get', 'count']],
        'text-size': ['interpolate', ['linear'], ['zoom'], 15, 8, 17, 10, 18, 13, 22, 20],
      },
      'paint': { 'text-color': '#33393D' },
    });
    map.addLayer({
      'id': 'crowds-names',
      'type': 'symbol',
      'source': 'crowds',
      'minzoom': 18,
      'layout': {
        'text-font': ['Noto Sans Bold'],
        'text-field': ['get', 'label'],
        'text-size': ['interpolate', ['linear'], ['zoom'], 18, 11, 21, 14],
        'text-max-width': 8,
        'text-variable-anchor': ['bottom', 'top'],
        'text-radial-offset': 1.8,
      },
      'paint': {
        'text-color': '#222',
        'text-halo-color': '#fff',
        'text-halo-width': 1.5,
      },
    });
  }

  // PARKING (from map-data, so offline saves carry it too)
  if (options.mapDataSource) {
    map.addLayer({
      'id': 'pois',
      'type': 'circle',
      'source': 'problems',
      'minzoom': PARKING_MIN_ZOOM,
      'paint': {
        'circle-radius': ['interpolate', ['linear'], ['zoom'], 12, 7, 18, 11],
        'circle-color': '#33393D', // granite: the base map's own car parks are blue squares
        'circle-stroke-color': '#fff',
        'circle-stroke-width': 1.5,
      },
      filter: PARKING_FILTER,
    });

    map.addLayer({
      'id': 'pois-texts',
      'type': 'symbol',
      'source': 'problems',
      'minzoom': PARKING_MIN_ZOOM,
      'layout': {
        'text-allow-overlap': true,
        'text-font': ['Noto Sans Bold'],
        'text-field': ['match', ['get', 'kind'], 'parking', 'P', 'R'],
        'text-size': ['interpolate', ['linear'], ['zoom'], 12, 9, 18, 14],
      },
      'paint': { 'text-color': '#fff' },
      filter: PARKING_FILTER,
    });
  }

  // AREA LABELS
  if (!!options.areaLabelsSource) {
    map.addSource('areas', {
      type: 'geojson',
      data: options.areaLabelsSource,
    });

    // Hulls take over from the circles once they're big enough (shapeZoom). A group's hull
    // covers the ground between its crags, so it's faint and dashed. It stays under the crag
    // hulls up to zoom 13, with the group's name on it (its point's label goes at the split).
    map.addLayer({
      'id': 'areas-group-hulls',
      'type': 'fill',
      'source': 'areas',
      'minzoom': GROUP_HULL_MIN_ZOOM,
      'maxzoom': GROUP_HULL_MAX_ZOOM,
      'filter': GROUP_HULL_FILTER,
      'paint': { 'fill-color': '#6F767A', 'fill-opacity': shapeShownExpression(0.06, 0) },
    });
    map.addLayer({
      'id': 'areas-group-hulls-outline',
      'type': 'line',
      'source': 'areas',
      'minzoom': GROUP_HULL_MIN_ZOOM,
      'maxzoom': GROUP_HULL_MAX_ZOOM,
      'filter': GROUP_HULL_FILTER,
      'paint': {
        'line-color': '#6F767A',
        'line-width': 1,
        'line-dasharray': [3, 2],
        'line-opacity': shapeShownExpression(0.45, 0),
      },
    });
    map.addLayer({
      'id': 'areas-hulls',
      'type': 'fill',
      'source': 'areas',
      'minzoom': GROUP_SPLIT_ZOOM,
      'maxzoom': 16,
      'filter': CRAG_HULL_FILTER,
      'paint': { 'fill-color': '#6F767A', 'fill-opacity': shapeShownExpression(0.18, 0) },
    });
    map.addLayer({
      'id': 'areas-hulls-outline',
      'type': 'line',
      'source': 'areas',
      'minzoom': GROUP_SPLIT_ZOOM,
      'maxzoom': 16,
      'filter': CRAG_HULL_FILTER,
      'paint': { 'line-color': '#6F767A', 'line-width': 1.5, 'line-opacity': shapeShownExpression(0.6, 0) },
    });

    map.addLayer({
      'id': 'areas-circles',
      'type': 'circle',
      'source': 'areas',
      'minzoom': 8,
      'maxzoom': 16,
      'filter': ['all', POINT_ONLY, areaVisibilityFilter()],
      'paint': {
        'circle-color': '#6F767A',
        'circle-opacity': shapeShownExpression(0, 0.25),
        'circle-stroke-color': '#6F767A',
        'circle-stroke-width': 1,
        'circle-stroke-opacity': shapeShownExpression(0, 0.5),
        'circle-radius': [
          'interpolate', ['linear'], ['zoom'],
          // Small crags still get a circle you can see and tap; big ones stay modest at 12+
          // so the hull that replaces the circle doesn't look like the crag shrinking
          8,  ['interpolate', ['linear'], ['get', 'problemCount'], 0, 6,  50, 10, 250, 16],
          12, ['interpolate', ['linear'], ['get', 'problemCount'], 0, 9,  50, 13, 250, 18],
        ],
      },
    });

    // The group's name on its hull once its point has gone. Added before the crag labels, so
    // a crag's name wins any overlap.
    map.addLayer({
      'id': 'areas-group-hull-names',
      'type': 'symbol',
      'source': 'areas',
      'minzoom': GROUP_SPLIT_ZOOM,
      'maxzoom': GROUP_HULL_MAX_ZOOM,
      'filter': GROUP_HULL_FILTER,
      // Inside the hull, shifting aside when a crag's name is in the way
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['Noto Sans Regular'], // offline downloads save Regular and Bold only
        'text-size': 12,
        'text-variable-anchor': ['center', 'top', 'bottom', 'left', 'right'],
        'text-radial-offset': 1.2,
      },
      'paint': {
        'text-color': '#6F767A',
        'text-halo-color': '#fff',
        'text-halo-width': 1.5,
      },
    });

    map.addLayer({
      'id': 'areas',
      'type': 'symbol',
      'source': 'areas',
      'minzoom': 8,
      'maxzoom': 16,
      'filter': [
        'all',
        POINT_ONLY,
        areaVisibilityFilter(),
        ['any', ['>=', ['zoom'], 10], ['==', ['get', 'priority'], 1]],
      ],
      'layout': {
        'symbol-sort-key': ['get', 'priority'],
        'text-field': ['get', 'name'],
        'text-size': [
          'interpolate', ['linear'], ['zoom'],
          10, 12,
          14, 16,
        ],
        'text-font': ['Noto Sans Bold'],
        'text-anchor': 'center',
      },
      'paint': {
        'text-color': '#333',
        'text-halo-color': '#fff',
        'text-halo-width': 1.5,
      },
    });
  }

  // CONTRIBUTE LAYERS

  if(options.contribute) {

    map.addSource('contribute', {
      type: 'geojson',
      data: options.contributeSource,
    });

    map.addLayer({
    'id': 'contribute-problems',
    'type': 'circle',
    'source': 'contribute',
    // 'source-layer': 'problems-ayes3a',
    // 'minzoom': 12,
    'layout': {
      'visibility': 'visible',
      'circle-sort-key': 
        [
          "case",
          ["has", "circuitId"],
          2,
          1
        ]
    },
    'paint': {
      'circle-radius': 
        [
          "interpolate",
          ["linear"],
          ["zoom"],
          12,
          6,
          17,
          20,
          18,
          25,
          19,
          50,
          20,
          50,
          21,
          50,
          22,
          20,
        ]
      ,
      'circle-color': "#FFCC02",
      'circle-opacity': 0.25,
      'circle-stroke-width': 2,
      'circle-stroke-color': 'white'
    },
    filter: [
      "match",
        ["geometry-type"],
        ["Point"],
        true,
        false
    ],
    });

    map.addLayer({
    'id': 'contribute-problems-texts',
    'type': 'symbol',
    'source': 'contribute',
    // 'source-layer': 'problems-ayes3a',
    'minzoom': 16,
    'layout': {
      'visibility': 'visible',
      'text-allow-overlap': true,
      'text-font': ['Noto Sans Regular'],
      'text-field': [
        "to-string",
        ["get", "name"]
      ],
      'text-size': [
        "interpolate",
        ["linear"],
        ["zoom"],
        19,
        10,
        22,
        20
      ],
    },
    'paint': {
      'text-color': "#333",
      'text-halo-color': "hsl(0, 0%, 100%)",
      'text-halo-width': 1,
    },
    filter: [
      "match",
        ["geometry-type"],
        ["Point"],
        true,
        false
    ],
    });
  }

}
