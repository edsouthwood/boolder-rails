import { describe, expect, test } from "bun:test"
import { CACHE_NAMES } from "offline_caches"
import { APP_CACHE, IMAGE_CACHE, MAP_CACHE, TOPO_CACHE } from "offline_areas"

describe("cache names", () => {
  test("offline_areas uses the names from offline_caches", () => {
    expect([APP_CACHE, TOPO_CACHE, MAP_CACHE, IMAGE_CACHE]).toEqual([CACHE_NAMES.app, CACHE_NAMES.topos, CACHE_NAMES.map, CACHE_NAMES.images])
  })

  test("the four names are distinct", () => {
    expect(new Set(Object.values(CACHE_NAMES)).size).toBe(4)
  })
})
