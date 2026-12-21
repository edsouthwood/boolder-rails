import { beforeEach, describe, expect, test } from "bun:test"
import { areaPageUrls, formatBytes, isOutdated, legacyUrl, savedAreas, savedState, searchOffline } from "offline_areas"

beforeEach(() => localStorage.clear())

describe("legacyUrl", () => {
  // Areas saved before addresses lost their /en prefix are cached under the old form
  test("swaps between the /en and plain forms", () => {
    expect(legacyUrl("/dartmoor/bonehill")).toBe("/en/dartmoor/bonehill")
    expect(legacyUrl("/en/dartmoor/bonehill")).toBe("/dartmoor/bonehill")
    expect(legacyUrl("/")).toBe("/en")
    expect(legacyUrl("/en")).toBe("/")
  })
})

describe("areaPageUrls", () => {
  test("keeps the area page and its boulders page", () => {
    expect(areaPageUrls({ area_url: "/dartmoor/bonehill", boulders_url: "/dartmoor/bonehill/boulders" }))
      .toEqual(["/dartmoor/bonehill", "/dartmoor/bonehill/boulders"])
  })

  // A phone can still hold the previous page's script while the server has moved on, or
  // the other way round: an offline-data reply without boulders_url saves just the area page.
  test("leaves out a boulders page the server didn't send", () => {
    expect(areaPageUrls({ area_url: "/dartmoor/bonehill" })).toEqual(["/dartmoor/bonehill"])
  })
})

describe("saved areas", () => {
  test("are listed by name, with old saves falling back to their slug", () => {
    localStorage.setItem("offline_area_saddle-tor", JSON.stringify({ name: "Saddle Tor", path: "/dartmoor/saddle-tor", version: "v2" }))
    localStorage.setItem("offline_area_bonehill-rocks", JSON.stringify({ version: "v1" }))
    localStorage.setItem("unrelated", "x")

    expect(savedAreas().map(a => [a.name, a.path])).toEqual([
      ["Bonehill Rocks", "/dartmoor/bonehill-rocks"],
      ["Saddle Tor", "/dartmoor/saddle-tor"]
    ])
  })

  test("a corrupt saved record reads as nothing rather than throwing", () => {
    localStorage.setItem("offline_area_broken", "{not json")
    expect(savedState("broken")).toBeNull()
  })
})

describe("isOutdated", () => {
  test("only when the server's version differs from the saved one", () => {
    expect(isOutdated({ version: "a" }, "b")).toBe(true)
    expect(isOutdated({ version: "a" }, "a")).toBe(false)
    expect(isOutdated({}, "a")).toBe(true) // saved before versions existed
    expect(isOutdated(null, "a")).toBe(false)
    expect(isOutdated({ version: "a" }, "")).toBe(false)
  })
})

describe("formatBytes", () => {
  test("uses the largest sensible unit", () => {
    expect(formatBytes(null)).toBe("unknown")
    expect(formatBytes(2048)).toBe("2 KB")
    expect(formatBytes(5 * 1024 * 1024)).toBe("5.0 MB")
    expect(formatBytes(3 * 1024 * 1024 * 1024)).toBe("3.0 GB")
  })
})

describe("searchOffline", () => {
  test("lists a crag once, not again for its hull", async () => {
    const bounds = { southWestLon: -3.8, southWestLat: 50.5, northEastLon: -3.7, northEastLat: 50.6 }
    const files = {
      "/map-data.geojson": { features: [] },
      "/area-labels.geojson": { features: [
        { type: "Feature", id: 4, geometry: { type: "Point", coordinates: [-3.75, 50.55] }, properties: { name: "Bonehill", path: "/dartmoor/bonehill", ...bounds } },
        { type: "Feature", id: "hull-4", geometry: { type: "Polygon", coordinates: [] }, properties: { name: "Bonehill", kind: "hull", path: "/dartmoor/bonehill", ...bounds } },
      ] },
    }
    const saved = new Set(["/dartmoor/bonehill"])
    const original = globalThis.caches
    globalThis.caches = {
      match: async path => files[path] ? new Response(JSON.stringify(files[path])) : (saved.has(path) ? new Response("ok") : undefined),
    }
    try {
      const results = await searchOffline("bonehill")
      expect(results.map(r => r.id)).toEqual([4])
    } finally {
      globalThis.caches = original
    }
  })
})
