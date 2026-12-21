import { Controller } from "@hotwired/stimulus"

// Boulders page: a link to #boulder-123 (from a problem's breadcrumb) opens that boulder
// and scrolls to it. The boulders are plain <details>, so everything else works without JS.
export default class extends Controller {
  connect() {
    this.openFromHash = this.openFromHash.bind(this)
    window.addEventListener("hashchange", this.openFromHash)
    this.openFromHash()
  }

  disconnect() {
    window.removeEventListener("hashchange", this.openFromHash)
  }

  openFromHash() {
    const id = decodeURIComponent(window.location.hash.slice(1))
    if (!id) return

    const details = this.element.querySelector(`details[id="${CSS.escape(id)}"]`)
    if (!details) return

    details.open = true
    details.scrollIntoView({ block: "start" })
  }
}
