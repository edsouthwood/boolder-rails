import { Controller } from '@hotwired/stimulus'

// A small MapLibre map with a single draggable marker that reads/writes the
// contribution's latitude/longitude inputs. Stays in sync with EXIF auto-fill
// (the contribution-photo controller dispatches `input` on those fields).
export default class extends Controller {
  static targets = ['map', 'latField', 'lonField']
  static values = { bounds: Object, mapDataUrl: String }

  connect() {
    if (typeof maplibregl === 'undefined') {
      window.addEventListener('maplibre-ready', () => this.connect(), { once: true })
      return
    }
    if (this.map) return // guard against double-connect after maplibre-ready

    const b = this.boundsValue
    const sw = b.south_west
    const ne = b.north_east

    this.map = new maplibregl.Map({
      container: this.mapTarget,
      style: 'https://tiles.openfreemap.org/styles/liberty',
      bounds: [[sw.lng, sw.lat], [ne.lng, ne.lat]],
      fitBoundsOptions: { padding: 40, maxZoom: 17 },
    })
    this.map.addControl(new maplibregl.NavigationControl())
    this.marker = null

    // Drop/move the marker by clicking the map.
    this.map.on('click', (e) => this.placeMarker(e.lngLat.lng, e.lngLat.lat, true))

    // Sync the marker when the fields change (manual typing or EXIF auto-fill).
    this.onFieldInput = () => this.syncFromFields()
    this.latFieldTarget.addEventListener('input', this.onFieldInput)
    this.lonFieldTarget.addEventListener('input', this.onFieldInput)

    this.map.on('load', () => {
      this.addBoulders()
      // If the fields already hold coords, show the marker there.
      this.syncFromFields()
    })
  }

  // Draw the area's boulder outlines so the contributor has a visual reference.
  addBoulders() {
    if (!this.hasMapDataUrlValue) return

    this.map.addSource('area-data', { type: 'geojson', data: this.mapDataUrlValue })
    this.map.addLayer({
      id: 'boulders',
      type: 'fill',
      source: 'area-data',
      paint: { 'fill-color': '#888', 'fill-opacity': 0.65 },
      filter: ['all', ['match', ['geometry-type'], ['Polygon'], true, false], ['!', ['has', 'rockId']]], // see OUTLINE_FILTER
    })
    this.map.addLayer({
      id: 'boulders-outline',
      type: 'line',
      source: 'area-data',
      paint: { 'line-color': '#555', 'line-width': 1.5 },
      filter: ['all', ['match', ['geometry-type'], ['Polygon'], true, false], ['!', ['has', 'rockId']]], // see OUTLINE_FILTER
    })
  }

  disconnect() {
    if (this.onFieldInput) {
      this.latFieldTarget.removeEventListener('input', this.onFieldInput)
      this.lonFieldTarget.removeEventListener('input', this.onFieldInput)
    }
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }

  placeMarker(lng, lat, writeFields = false) {
    if (this.marker) {
      this.marker.setLngLat([lng, lat])
    } else {
      this.marker = new maplibregl.Marker({ draggable: true, color: '#33393D' })
        .setLngLat([lng, lat])
        .addTo(this.map)
      this.marker.on('dragend', () => {
        const p = this.marker.getLngLat()
        this.writeFields(p.lat, p.lng)
      })
    }
    if (writeFields) this.writeFields(lat, lng)
  }

  // Writes back without firing `input`, so it won't loop through onFieldInput.
  writeFields(lat, lng) {
    this.latFieldTarget.value = lat.toFixed(6)
    this.lonFieldTarget.value = lng.toFixed(6)
  }

  syncFromFields() {
    const lat = parseFloat(this.latFieldTarget.value)
    const lng = parseFloat(this.lonFieldTarget.value)
    if (Number.isNaN(lat) || Number.isNaN(lng)) return

    this.placeMarker(lng, lat)
    this.map.flyTo({ center: [lng, lat], zoom: 17, animate: false })
  }
}
