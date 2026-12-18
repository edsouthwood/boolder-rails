import { describe, expect, test } from "bun:test"
import { outcropFaces } from "lidar_suggestions"

// A 20 × 20 grid at 0.5 m a pixel: flat ground at 0 m on the left, a 3 m step up from
// column 10 onward (an outcrop face running north–south).
function stepGrid(stepHeight) {
  const w = 20, h = 20
  const ground = new Float32Array(w * h)
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) ground[y * w + x] = x >= 10 ? stepHeight : 0
  return { w, h, ground, surface: ground.slice() }
}

describe("outcropFaces", () => {
  test("marks a steep face and the rock top uphill of it, not the flat ground below", () => {
    const { w, h, ground, surface } = stepGrid(3)
    const { mask, drop } = outcropFaces(surface, ground, w, h, 0.5)
    const at = (x, y) => mask[y * w + x]

    expect(at(9, 10)).toBe(1) // the face
    expect(drop[10 * w + 9]).toBeCloseTo(3)
    expect(at(12, 10)).toBe(1) // the strip on top
    expect(at(3, 10)).toBe(0) // flat ground well below
  })

  test("ignores a slope too small to be rock", () => {
    const { w, h, ground, surface } = stepGrid(0.5)
    const { mask } = outcropFaces(surface, ground, w, h, 0.5)
    expect(mask.some(v => v === 1)).toBe(false)
  })
})
