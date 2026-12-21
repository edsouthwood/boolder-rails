import { Controller } from '@hotwired/stimulus'
import { insertionIndexOnLine, lengthMetres, parseGpx, simplify, walkingMinutes } from 'approach_path'

// Parking tab: place the parking spot and draw the suggested approach to the crag.
// Path mode: click the map to add a point at the end, click the line to add one in between,
// drag a point to move it, click a point to remove it. A GPX file fills the path (thinned to
// within 3 m), ready to tidy. Parking mode: click the map to put a new parking spot there.
// Parking already on the map nearby (Add only) shows as hollow Ps: click one to pick it.
// The path goes to the server as JSON [[lon, lat], ...] (PoiRoute#path_json=).
export default class extends Controller {
  static targets = ['map', 'pathInput', 'summary', 'lat', 'lon', 'distance', 'distanceNote', 'transport', 'modeButton', 'gpxError', 'parkingChoice']
  static values = { geojsonUrl: String, bounds: Object, path: Array, nearby: Array }

  connect() {
    if (typeof maplibregl === 'undefined') {
      window.addEventListener('maplibre-ready', () => this.connect(), { once: true })
      return
    }
    this.coords = this.pathValue.slice()
    this.pointMarkers = []
    this.mode = 'path'

    const { south_west: sw, north_east: ne } = this.boundsValue
    const parking = this.parkingLngLat()
    const bounds = new maplibregl.LngLatBounds([sw.lng, sw.lat], [ne.lng, ne.lat])
    if (parking) bounds.extend(parking)
    this.coords.forEach(c => bounds.extend(c))
    this.nearbyValue.forEach(spot => bounds.extend([spot.lon, spot.lat]))
    this.nearbyMarkers = {}

    this.map = new maplibregl.Map({
      container: this.mapTarget,
      style: 'https://tiles.openfreemap.org/styles/liberty',
      bounds,
      fitBoundsOptions: { padding: 60, maxZoom: 17 },
    })
    this.map.addControl(new maplibregl.NavigationControl())
    this.map.addControl(new maplibregl.ScaleControl({ maxWidth: 100, unit: 'metric' }))
    this.map.on('load', () => this.loadLayers())
    this.showMode()
  }

  disconnect() {
    this.map?.remove()
  }

  loadLayers() {
    this.map.addSource('crag', { type: 'geojson', data: this.geojsonUrlValue })
    this.map.addLayer({ id: 'crag-boulders', type: 'fill', source: 'crag', paint: { 'fill-color': '#888', 'fill-opacity': 0.7 },
      filter: ['==', ['geometry-type'], 'Polygon'] })

    this.map.addSource('approach', { type: 'geojson', data: this.lineData() })
    // A wide invisible line makes the path easy to click to insert a point
    this.map.addLayer({ id: 'approach-hit', type: 'line', source: 'approach', paint: { 'line-color': '#000', 'line-opacity': 0, 'line-width': 14 } })
    this.map.addLayer({ id: 'approach', type: 'line', source: 'approach', layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: { 'line-color': '#33393D', 'line-width': 3, 'line-dasharray': [2, 1.5] } })

    this.map.on('click', (e) => this.mapClicked(e))
    this.map.on('mouseenter', 'approach-hit', () => { if (this.mode === 'path') this.map.getCanvas().style.cursor = 'copy' })
    this.map.on('mouseleave', 'approach-hit', () => { this.map.getCanvas().style.cursor = '' })

    this.drawParking()
    this.drawNearby()
    this.redraw()
  }

  // --- modes ---

  setMode(event) {
    this.mode = event.params.mode
    this.showMode()
  }

  showMode() {
    this.modeButtonTargets.forEach(button => {
      const on = button.dataset.approachEditorModeParam === this.mode
      button.classList.toggle('bg-granite', on)
      button.classList.toggle('text-white', on)
      button.setAttribute('aria-pressed', on)
    })
  }

  mapClicked(e) {
    if (e.originalEvent?.target?.closest?.('.maplibregl-marker')) return
    const point = [e.lngLat.lng, e.lngLat.lat]
    if (this.mode === 'parking') {
      if (!this.hasLatTarget || this.latTarget.disabled) return
      this.latTarget.value = point[1].toFixed(6)
      this.lonTarget.value = point[0].toFixed(6)
      this.choose('')
      return
    }
    const onLine = this.coords.length >= 2 && this.map.queryRenderedFeatures(e.point, { layers: ['approach-hit'] }).length
    if (onLine) {
      this.coords.splice(insertionIndexOnLine(this.coords, point), 0, point)
    } else {
      this.coords.push(point)
    }
    this.redraw()
  }

  // --- parking ---

  parkingLngLat() {
    if (!this.hasLatTarget) return null
    const lat = parseFloat(this.latTarget.value.replace(',', '.'))
    const lon = parseFloat(this.lonTarget.value.replace(',', '.'))
    return Number.isFinite(lat) && Number.isFinite(lon) ? [lon, lat] : null
  }

  // Also run when the lat/lon boxes change (typed or pasted)
  drawParking() {
    if (!this.map) return
    const lngLat = this.parkingLngLat()
    if (!lngLat) { this.parkingMarker?.remove(); this.parkingMarker = null; return }
    if (!this.parkingMarker) {
      const el = document.createElement('div')
      el.classList.add('flex', 'items-center', 'justify-center', 'w-6', 'h-6', 'rounded-full', 'bg-granite', 'text-white', 'text-xs', 'font-bold', 'border-2', 'border-white', 'shadow')
      el.textContent = 'P'
      el.title = 'Parking'
      this.parkingMarker = new maplibregl.Marker({ element: el }).setLngLat(lngLat).addTo(this.map)
    } else {
      this.parkingMarker.setLngLat(lngLat)
    }
    this.drawNearby()
  }

  // The picked parking: a nearby spot's id, or '' for a new one (no choice offered: new)
  chosenParking() {
    return this.parkingChoiceTargets.find(radio => radio.checked)?.value ?? ''
  }

  choose(id) {
    const radio = this.parkingChoiceTargets.find(r => r.value === String(id))
    if (radio) radio.checked = true
    this.drawNearby()
  }

  // Also run when a parking radio button changes
  drawNearby() {
    if (!this.map) return
    const chosen = this.chosenParking()
    this.nearbyValue.forEach(spot => {
      let marker = this.nearbyMarkers[spot.id]
      if (!marker) {
        const el = document.createElement('button')
        el.type = 'button'
        el.textContent = 'P'
        el.title = `${spot.name}: click to use this parking`
        // classList only, never className: MapLibre's own marker classes position it
        el.classList.add('flex', 'items-center', 'justify-center', 'w-6', 'h-6', 'rounded-full', 'text-xs', 'font-bold', 'border-2', 'shadow', 'cursor-pointer')
        el.addEventListener('click', (e) => { e.stopPropagation(); this.choose(spot.id) })
        const popup = new maplibregl.Popup({ offset: 14, closeButton: false }).setText(spot.name)
        marker = this.nearbyMarkers[spot.id] = new maplibregl.Marker({ element: el }).setLngLat([spot.lon, spot.lat]).setPopup(popup).addTo(this.map)
        el.addEventListener('mouseenter', () => popup.setLngLat([spot.lon, spot.lat]).addTo(this.map))
        el.addEventListener('mouseleave', () => popup.remove())
      }
      const picked = String(spot.id) === chosen
      const on = ['bg-granite', 'text-white', 'border-white', 'ring-2', 'ring-amber-400']
      const off = ['bg-white', 'text-granite', 'border-granite']
      marker.getElement().classList.remove(...(picked ? off : on))
      marker.getElement().classList.add(...(picked ? on : off))
    })
    // The new-spot marker only means something while "a new parking spot" is picked
    this.parkingMarker?.getElement().classList.toggle('hidden', chosen !== '')
  }

  // --- path ---

  undo() {
    this.coords.pop()
    this.redraw()
  }

  clear() {
    if (this.coords.length && !confirm('Remove the whole path?')) return
    this.coords = []
    this.redraw()
  }

  reverse() {
    this.coords.reverse()
    this.redraw()
  }

  async loadGpx(event) {
    const file = event.target.files[0]
    if (!file) return
    this.gpxErrorTarget.textContent = ''
    try {
      this.coords = simplify(parseGpx(await file.text()), 3)
      this.redraw()
      this.fitPath()
    } catch (error) {
      this.gpxErrorTarget.textContent = error.message
    }
    event.target.value = ''
  }

  fitPath() {
    if (this.coords.length < 2) return
    const bounds = new maplibregl.LngLatBounds(this.coords[0], this.coords[0])
    this.coords.forEach(c => bounds.extend(c))
    this.map.fitBounds(bounds, { padding: 60, maxZoom: 17 })
  }

  lineData() {
    return { type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: this.coords.length >= 2 ? this.coords : [] } }
  }

  redraw() {
    this.map.getSource('approach')?.setData(this.lineData())
    this.pointMarkers.forEach(m => m.remove())
    this.pointMarkers = this.coords.map((coord, index) => this.pointMarker(coord, index))
    this.pathInputTarget.value = this.coords.length >= 2 ? JSON.stringify(this.coords) : ''
    this.showSummary()
  }

  pointMarker(coord, index) {
    const el = document.createElement('div')
    const end = index === 0 || index === this.coords.length - 1
    el.className = `rounded-full border-2 border-white shadow cursor-move ${end ? 'w-4 h-4 bg-granite' : 'w-3 h-3 bg-amber-500'}`
    el.title = index === 0 ? 'Start (click to remove, drag to move)' : 'Click to remove, drag to move'
    const marker = new maplibregl.Marker({ element: el, draggable: true }).setLngLat(coord).addTo(this.map)
    let dragged = false
    marker.on('dragstart', () => { dragged = true })
    marker.on('dragend', () => {
      const { lng, lat } = marker.getLngLat()
      this.coords[index] = [lng, lat]
      this.redraw()
    })
    el.addEventListener('click', (e) => {
      e.stopPropagation()
      if (dragged) { dragged = false; return }
      this.coords.splice(index, 1)
      this.redraw()
    })
    return marker
  }

  showSummary() {
    const hasPath = this.coords.length >= 2
    const transport = this.hasTransportTarget ? this.transportTarget.value : 'walking'
    if (hasPath) {
      const metres = Math.round(lengthMetres(this.coords))
      this.summaryTarget.textContent = `${this.coords.length} points, ${metres} m, about ${walkingMinutes(metres, transport)} min ${transport === 'bike' ? 'by bike' : 'walk'}`
    } else {
      this.summaryTarget.textContent = this.coords.length === 1 ? '1 point: click again to continue the path' : 'No path yet'
    }
    // With a path, the distance is its length (worked out again on the server)
    if (this.hasDistanceTarget) {
      this.distanceTarget.disabled = hasPath
      if (hasPath) this.distanceTarget.value = Math.round(lengthMetres(this.coords))
      this.distanceNoteTarget.classList.toggle('hidden', !hasPath)
    }
  }
}
