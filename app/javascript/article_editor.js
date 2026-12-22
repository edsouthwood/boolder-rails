// The parts of the guest article editor that don't touch the page
// (controllers/article_editor_controller.js does that).

// What to offer in the problem picker: problems only, and not ones already on the list
export function pickableProblems(results, listedIds) {
  const listed = new Set(listedIds.map(Number))
  return results.filter((result) => result.type === "Problem" && !listed.has(Number(result.id)))
}

// "35 left", counting as the server does (characters, not UTF-16 units; ends trimmed)
export function charactersLeft(text, limit) {
  const left = limit - [...text.trim()].length
  return left < 0 ? `${-left} too many` : `${left} left`
}

// Saves one box at a time, in order. A newer value for the same box replaces the one
// waiting, and a save that couldn't reach the server stays queued and is tried again, so a
// dropped signal loses nothing while the page is open.
//
//   send(job) resolves to { ok: true }, { ok: false, retry: true } or { ok: false, error }
//   onChange(state, { key, error }) state is "saving", "accepted" or "refused" for one box,
//   "waiting" when the server can't be reached, "saved" when everything is
export class SaveQueue {
  constructor({ send, onChange = () => {}, retryMs = 5000, setTimer = (fn, ms) => setTimeout(fn, ms) }) {
    this.send = send
    this.onChange = onChange
    this.retryMs = retryMs
    this.setTimer = setTimer
    this.jobs = new Map()
    this.refused = new Set()
  }

  get empty() {
    return this.jobs.size === 0
  }

  // Everything is on the server, and nothing was turned down
  get clean() {
    return this.empty && this.refused.size === 0
  }

  add(key, job) {
    this.jobs.set(key, job)
    return this.flush()
  }

  forget(prefix) {
    for (const key of [...this.jobs.keys()]) if (key.startsWith(prefix)) this.jobs.delete(key)
    for (const key of [...this.refused]) if (key.startsWith(prefix)) this.refused.delete(key)
  }

  // Resolves once the queue is empty or the server can't be reached
  flush() {
    this.running ||= this.run().finally(() => { this.running = null })
    return this.running
  }

  async run() {
    while (this.jobs.size) {
      const [key, job] = this.jobs.entries().next().value
      this.onChange("saving", { key })
      const result = await this.send(job).catch(() => ({ ok: false, retry: true }))

      if (!result.ok && result.retry) {
        this.onChange("waiting", { key })
        this.scheduleRetry()
        return
      }
      // Typed in again while this was being sent: leave the newer value to go next
      if (this.jobs.get(key) === job) this.jobs.delete(key)
      if (result.ok) {
        this.refused.delete(key)
        this.onChange("accepted", { key })
      } else {
        this.refused.add(key)
        this.onChange("refused", { key, error: result.error })
      }
    }
    if (this.clean) this.onChange("saved", {})
  }

  scheduleRetry() {
    if (this.retryPending) return
    this.retryPending = true
    this.setTimer(() => {
      this.retryPending = false
      this.flush()
    }, this.retryMs)
  }
}
