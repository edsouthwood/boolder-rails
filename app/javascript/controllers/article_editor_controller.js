import { Controller } from "@hotwired/stimulus"
import { SaveQueue, charactersLeft, pickableProblems } from "article_editor"

const TYPING_PAUSE_MS = 1200
const REQUEST_TIMEOUT_MS = 20000
const UPLOAD_TIMEOUT_MS = 180000

// The page a guest writes their article on (writing/articles/show). Every box saves itself
// (on a pause in typing and on leaving it), photos upload when chosen, and problems are
// added, moved and removed straight away. Boxes say where they save with data-save-url and
// data-param on an ancestor and data-field on themselves.
export default class extends Controller {
  static targets = ["status", "search", "results", "entries", "entry"]
  static values = { entriesUrl: String, maxSize: Number, types: Array }

  connect() {
    this.timers = new Map()
    this.uploading = 0
    this.queue = new SaveQueue({ send: (job) => this.sendField(job), onChange: (state, detail) => this.showState(state, detail) })
    this.warnUnsaved = (event) => { if (this.unsaved) event.preventDefault() }
    this.backOnline = () => this.queue.flush()
    window.addEventListener("beforeunload", this.warnUnsaved)
    window.addEventListener("online", this.backOnline)
    this.element.querySelectorAll("[data-field]").forEach((field) => this.count(field))
    this.renumber()
  }

  disconnect() {
    window.removeEventListener("beforeunload", this.warnUnsaved)
    window.removeEventListener("online", this.backOnline)
  }

  get unsaved() {
    return this.timers.size > 0 || !this.queue.empty || this.uploading > 0
  }

  // --- Text boxes ---

  typed({ target }) {
    this.count(target)
    clearTimeout(this.timers.get(target))
    this.timers.set(target, setTimeout(() => this.saveField(target), TYPING_PAUSE_MS))
  }

  left({ target }) {
    if (this.timers.has(target)) this.saveField(target)
  }

  saveField(field) {
    clearTimeout(this.timers.get(field))
    this.timers.delete(field)
    const { saveUrl, param } = field.closest("[data-save-url]").dataset
    return this.queue.add(`${saveUrl}#${field.dataset.field}`, { url: saveUrl, body: { [param]: { [field.dataset.field]: field.value } } })
  }

  async sendField({ url, body }) {
    const { ok, status, data } = await this.request("PATCH", url, body)
    if (ok) return { ok }
    // The server is down or too busy: worth another go. Anything else needs the writer.
    if (status >= 500 || status === 429) return { ok, retry: true }
    return { ok, error: data?.error || "Not saved. Copy your words somewhere safe, then reload the page." }
  }

  count(field) {
    const counter = field.closest("[data-box]")?.querySelector("[data-counter]")
    if (counter) counter.textContent = charactersLeft(field.value, Number(field.maxLength))
  }

  showState(state, { key, error }) {
    const messages = { saving: "Saving…", saved: "All saved", waiting: "Not saved yet: no connection. Keep this page open and it will try again." }
    if (messages[state]) this.say(messages[state], state === "waiting")
    if (state === "refused") this.say("Something wasn't saved: see the red note", true)
    if (state === "accepted" || state === "refused") this.showFieldError(key, error)
  }

  showFieldError(key, error = "") {
    const field = [...this.element.querySelectorAll("[data-field]")]
      .find((el) => `${el.closest("[data-save-url]").dataset.saveUrl}#${el.dataset.field}` === key)
    const note = field?.closest("[data-box]")?.querySelector("[data-error]")
    if (note) note.textContent = error
  }

  say(message, problem = false) {
    this.statusTarget.textContent = message
    this.statusTarget.classList.toggle("text-red-700", problem)
    this.statusTarget.classList.toggle("text-muted", !problem)
  }

  // --- Photos ---

  async upload({ target: input }) {
    const file = input.files[0]
    if (!file) return
    const box = input.closest("[data-photo]")
    const error = box.querySelector("[data-error]")
    error.textContent = ""
    if (!this.typesValue.includes(file.type)) return this.refusePhoto(input, "That file isn't a JPEG, PNG or WebP photo.")
    if (file.size > this.maxSizeValue) return this.refusePhoto(input, `That photo is over ${Math.round(this.maxSizeValue / 1048576)} MB.`)

    const body = new FormData()
    body.append("photo", file)
    this.uploading += 1
    this.say("Uploading photo…")
    try {
      const { ok, data } = await this.request("PATCH", input.closest("[data-save-url]").dataset.saveUrl, body, UPLOAD_TIMEOUT_MS)
      if (!ok) return this.refusePhoto(input, data?.error || "The photo didn't upload. Try again.")
      this.showPhoto(box, data.photo_url)
      this.say("Photo saved")
    } catch {
      this.refusePhoto(input, "The photo didn't upload: no connection. Choose it again to retry.")
    } finally {
      this.uploading -= 1
      input.value = ""
    }
  }

  refusePhoto(input, message) {
    input.closest("[data-photo]").querySelector("[data-error]").textContent = message
    this.say("Photo not saved", true)
    input.value = ""
  }

  async removePhoto({ target }) {
    if (!window.confirm("Remove this photo?")) return
    const box = target.closest("[data-photo]")
    if (await this.act("PATCH", target.closest("[data-save-url]").dataset.saveUrl, { remove_photo: true })) this.showPhoto(box, null)
  }

  showPhoto(box, url) {
    const image = box.querySelector("img")
    if (url) image.src = url
    else image.removeAttribute("src")
    box.querySelectorAll("[data-with-photo]").forEach((el) => el.classList.toggle("hidden", !url))
    box.querySelectorAll("[data-without-photo]").forEach((el) => el.classList.toggle("hidden", !!url))
  }

  // --- The list of problems ---

  search() {
    clearTimeout(this.searchTimer)
    this.searchTimer = setTimeout(() => this.runSearch(), 350)
  }

  async runSearch() {
    const query = this.searchTarget.value.trim()
    this.resultsTarget.replaceChildren()
    if (query.length < 2) return

    let results
    try {
      const response = await fetch(`/search?${new URLSearchParams({ query })}`, { signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS) })
      if (!response.ok) throw new Error(response.status)
      results = await response.json()
    } catch {
      return this.resultNote("Search isn't working. Check your connection and try again.")
    }
    if (query !== this.searchTarget.value.trim()) return // typed on since

    const problems = pickableProblems(results, this.entryTargets.map((entry) => entry.dataset.problemId))
    if (!problems.length) return this.resultNote("No problem by that name, or it's already on your list.")
    this.resultsTarget.replaceChildren(...problems.map((problem) => this.resultButton(problem)))
  }

  resultNote(text) {
    const note = document.createElement("p")
    note.className = "px-3 py-3 text-sm text-muted"
    note.textContent = text
    this.resultsTarget.replaceChildren(note)
  }

  resultButton(problem) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = "flex w-full items-center justify-between gap-3 px-3 py-3 text-left hover:bg-ground focus:bg-ground"
    const name = document.createElement("span")
    name.className = "font-medium text-granite"
    name.textContent = [problem.name, (problem.grade || "").toUpperCase()].filter(Boolean).join("  ")
    const area = document.createElement("span")
    area.className = "text-sm text-muted"
    area.textContent = problem.area_name
    button.append(name, area)
    button.addEventListener("click", () => this.add(problem.id))
    return button
  }

  async add(problemId) {
    if (this.adding) return
    this.adding = true
    const data = await this.act("POST", this.entriesUrlValue, { problem_id: problemId })
    this.adding = false
    if (!data) return

    this.entriesTarget.insertAdjacentHTML("beforeend", data.html)
    this.searchTarget.value = ""
    this.resultsTarget.replaceChildren()
    this.renumber()
    const entry = this.entryTargets.at(-1)
    entry.querySelectorAll("[data-field]").forEach((field) => this.count(field))
    entry.querySelector("textarea").focus()
  }

  async move({ target, params: { direction } }) {
    const entry = target.closest("[data-article-editor-target=entry]")
    const data = await this.act("POST", `${entry.dataset.saveUrl}/move`, { direction })
    if (!data?.moved) return

    if (direction < 0) entry.previousElementSibling?.before(entry)
    else entry.nextElementSibling?.after(entry)
    this.renumber()
    entry.scrollIntoView({ block: "nearest", behavior: "smooth" })
  }

  async remove({ target }) {
    const entry = target.closest("[data-article-editor-target=entry]")
    if (!window.confirm("Take this problem off your list? What you wrote about it goes too.")) return
    if (!await this.act("DELETE", entry.dataset.saveUrl)) return

    entry.querySelectorAll("[data-field]").forEach((field) => { clearTimeout(this.timers.get(field)); this.timers.delete(field) })
    this.queue.forget(`${entry.dataset.saveUrl}#`)
    entry.remove()
    this.renumber()
  }

  renumber() {
    this.entryTargets.forEach((entry, index) => {
      entry.querySelector("[data-number]").textContent = index + 1
      entry.querySelector("[data-up]").disabled = index === 0
      entry.querySelector("[data-down]").disabled = index === this.entryTargets.length - 1
    })
  }

  // --- Leaving the page ---

  // Preview and Send both show what's on the server, so get everything there first
  async saveThenGo(event) {
    if (this.leaving) return
    event.preventDefault()
    const { currentTarget: element, submitter } = event
    for (const field of [...this.timers.keys()]) this.saveField(field)
    await this.queue.flush()
    // With nothing to save that resolves while the browser is still handling this submit,
    // when it ignores requestSubmit(): let it finish first
    await new Promise((resolve) => setTimeout(resolve))
    if (this.uploading > 0) return this.say("Wait for the photo to finish uploading", true)
    if (!this.queue.clean) return this.say("Something isn't saved yet, so this has to wait. Check your connection and any red notes.", true)

    this.leaving = true
    if (element.tagName === "FORM") element.requestSubmit(submitter)
    else window.location = element.href
  }

  // --- Requests ---

  // A one-off change (add, move, remove): the answer, or null after saying what went wrong
  async act(method, url, body) {
    try {
      const { ok, data } = await this.request(method, url, body)
      if (ok) {
        this.say("All saved")
        return data
      }
      this.say(data?.error || "That didn't work. Reload the page and try again.", true)
    } catch {
      this.say("No connection, so that wasn't done. Try again.", true)
    }
    return null
  }

  async request(method, url, body, timeout = REQUEST_TIMEOUT_MS) {
    const headers = { Accept: "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content || "" }
    if (body && !(body instanceof FormData)) {
      headers["Content-Type"] = "application/json"
      body = JSON.stringify(body)
    }
    const response = await fetch(url, { method, headers, body, signal: AbortSignal.timeout(timeout) })
    const data = await response.json().catch(() => null)
    return { ok: response.ok && data !== null, status: response.status, data }
  }
}
