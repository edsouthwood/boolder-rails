import { Controller } from "@hotwired/stimulus"

// A read-only box and a Copy button
export default class extends Controller {
  static targets = ["source", "button"]

  async copy() {
    this.sourceTarget.select()
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      this.buttonTarget.textContent = "Copied"
    } catch {
      this.buttonTarget.textContent = "Press Ctrl+C" // it's selected, ready to copy
    }
  }
}
