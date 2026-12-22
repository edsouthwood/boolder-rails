import { describe, expect, test } from "bun:test"
import { SaveQueue, charactersLeft, pickableProblems } from "article_editor"

test("the picker offers problems that aren't listed yet", () => {
  const results = [{ type: "Area", id: 1 }, { type: "Problem", id: 1 }, { type: "Problem", id: 2 }]
  expect(pickableProblems(results, ["2"])).toEqual([{ type: "Problem", id: 1 }])
})

test("characters left counts as the server does", () => {
  expect(charactersLeft(" abc ", 10)).toBe("7 left")
  expect(charactersLeft("🧗🧗", 3)).toBe("1 left")
  expect(charactersLeft("abcd", 3)).toBe("1 too many")
})

describe("SaveQueue", () => {
  const setup = (send) => {
    const states = []
    const retries = []
    const queue = new SaveQueue({ send, onChange: (state) => states.push(state), setTimer: (fn) => retries.push(fn) })
    return { queue, states, retries }
  }

  test("a save that can't reach the server waits, then goes when retried", async () => {
    let online = false
    const sent = []
    const { queue, states, retries } = setup(async (job) => {
      if (!online) throw new Error("offline")
      sent.push(job)
      return { ok: true }
    })
    await queue.add("title", "one")
    await queue.add("intro", "two")
    expect(queue.clean).toBe(false)
    expect(states).toContain("waiting")
    expect(retries.length).toBe(1)

    online = true
    retries[0]()
    await queue.flush()
    expect(sent).toEqual(["one", "two"])
    expect(queue.clean).toBe(true)
    expect(states.at(-1)).toBe("saved")
  })

  test("typing again during a save sends the newer value too", async () => {
    const sent = []
    let release
    const { queue } = setup((job) => {
      sent.push(job)
      return sent.length === 1 ? new Promise((resolve) => { release = () => resolve({ ok: true }) }) : Promise.resolve({ ok: true })
    })
    queue.add("title", "old")
    const done = queue.add("title", "new")
    release()
    await done
    expect(sent).toEqual(["old", "new"])
    expect(queue.empty).toBe(true)
  })

  test("a refused box isn't retried, blocks sending, and clears once it saves", async () => {
    let ok = false
    const { queue, retries } = setup(async () => (ok ? { ok } : { ok, error: "too long" }))
    await queue.add("title", "x")
    expect(retries.length).toBe(0)
    expect(queue.empty).toBe(true)
    expect(queue.clean).toBe(false)
    ok = true
    await queue.add("title", "y")
    expect(queue.clean).toBe(true)
  })

  test("a removed problem's boxes are forgotten", async () => {
    const { queue } = setup(async () => ({ ok: false, error: "gone" }))
    await queue.add("/entries/1#reason", "x")
    queue.forget("/entries/1#")
    expect(queue.clean).toBe(true)
  })
})
