import { afterEach, beforeEach, describe, expect, test } from "bun:test"
import { flushQueuedReports, newReport, queueReport, queuedReports, sendReport, RetryLater } from "offline_reports"

const FORM_HTML = `<form data-report-form-target="form" action="/reports" method="post">
  <input type="hidden" name="authenticity_token" value="csrf">
  <input type="hidden" name="spinner" value="spin">
  <textarea name="contribution[comment]"></textarea>
</form>`

// A fake server: answers the form GET, and hands each report POST to `onPost`, which
// returns a Response or throws (as fetch does when the reply never arrives).
let posts
let onPost
const realFetch = globalThis.fetch
const realSetTimeout = globalThis.setTimeout

beforeEach(() => {
  localStorage.clear()
  posts = []
  onPost = () => new Response(JSON.stringify({ ok: true }), { status: 201 })
  globalThis.fetch = async (url, options = {}) => {
    if (String(url).startsWith("/reports/new")) return new Response(FORM_HTML, { status: 200 })
    posts.push(Object.fromEntries(options.body.entries()))
    return onPost()
  }
  // Skip the 4.5 s spam-check wait
  globalThis.setTimeout = (fn, _ms, ...args) => realSetTimeout(fn, 0, ...args)
})

afterEach(() => {
  globalThis.fetch = realFetch
  globalThis.setTimeout = realSetTimeout
})

const fields = { comment: "Grade is wrong", name: "Ed", email: "ed@example.com", problemId: "7", problemLabel: "Flagpole 5" }

describe("newReport", () => {
  test("gives each report its own client key", () => {
    const a = newReport(fields)
    const b = newReport(fields)
    expect(a.clientKey).toBeTruthy()
    expect(a.clientKey).not.toBe(b.clientKey)
    expect(a.comment).toBe("Grade is wrong")
  })
})

describe("sendReport", () => {
  test("posts the fresh form's fields, the report and its client key", async () => {
    const report = newReport(fields)
    expect(await sendReport(report)).toEqual({ ok: true })
    expect(posts[0]).toMatchObject({
      authenticity_token: "csrf",
      spinner: "spin",
      "contribution[comment]": "Grade is wrong",
      "contribution[problem_id]": "7",
      "contribution[client_key]": report.clientKey
    })
  })

  test("a report queued before client keys existed sends without one", async () => {
    await sendReport({ ...fields })
    expect(posts[0]).not.toHaveProperty("contribution[client_key]")
  })

  test("a lost reply means retry later", async () => {
    onPost = () => { throw new TypeError("network timeout") }
    await expect(sendReport(newReport(fields))).rejects.toBeInstanceOf(RetryLater)
  })
})

describe("flushQueuedReports", () => {
  test("a report whose reply was lost is retried with the same client key", async () => {
    const report = newReport(fields)
    queueReport(report)

    onPost = () => { throw new TypeError("network timeout") } // the server saved it, the phone never heard
    expect(await flushQueuedReports()).toEqual({ sent: [], rejected: [] })
    expect(queuedReports()).toHaveLength(1)

    onPost = () => new Response(JSON.stringify({ ok: true }), { status: 201 }) // the server says "already have it"
    const { sent } = await flushQueuedReports()
    expect(sent).toHaveLength(1)
    expect(queuedReports()).toEqual([])

    expect(posts.map(post => post["contribution[client_key]"])).toEqual([report.clientKey, report.clientKey])
  })

  test("a report the server rejects for good is dropped", async () => {
    queueReport(newReport(fields))
    onPost = () => new Response(JSON.stringify({ errors: ["Email is invalid"] }), { status: 422 })
    const { rejected } = await flushQueuedReports()
    expect(rejected).toHaveLength(1)
    expect(queuedReports()).toEqual([])
  })
})
