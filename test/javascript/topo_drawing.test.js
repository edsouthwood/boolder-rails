import { describe, expect, test } from "bun:test"
import { drawDot, drawPath, pointFromClick, startAreaMidpoint, LINE_RED } from "topo_drawing"

// Records canvas calls instead of drawing
function fakeContext(width = 200, height = 100) {
  const calls = []
  const ctx = { canvas: { width, height }, calls }
  for (const name of ["beginPath", "arc", "fill", "stroke", "moveTo", "lineTo", "closePath", "bezierCurveTo"]) {
    ctx[name] = (...args) => calls.push([name, ...args])
  }
  return ctx
}

describe("pointFromClick", () => {
  test("is a fraction of the canvas, rounded to 4 places", () => {
    const canvas = { getBoundingClientRect: () => ({ left: 10, top: 20, width: 300, height: 300 }) }
    expect(pointFromClick({ clientX: 110, clientY: 120 }, canvas)).toEqual({ x: 0.3333, y: 0.3333 })
  })
})

describe("drawing", () => {
  test("a dot is placed in canvas pixels", () => {
    const ctx = fakeContext()
    drawDot(ctx, { x: 0.5, y: 0.5 }, LINE_RED)
    expect(ctx.calls).toContainEqual(["arc", 100, 50, 6, 0, Math.PI * 2])
    expect(ctx.fillStyle).toBe(LINE_RED)
  })

  test("a path needs two points", () => {
    const ctx = fakeContext()
    drawPath(ctx, [{ x: 0, y: 0 }], LINE_RED, 3)
    expect(ctx.calls).toEqual([])
  })

  test("a path moves to its first point and lines to the rest", () => {
    const ctx = fakeContext()
    drawPath(ctx, [{ x: 0, y: 0 }, { x: 1, y: 1 }], LINE_RED, 3)
    expect(ctx.calls).toEqual([["beginPath"], ["moveTo", 0, 0], ["lineTo", 200, 100], ["stroke"]])
  })
})

describe("startAreaMidpoint", () => {
  // A diamond is symmetric, so the curve's midpoint between two corners sits on the
  // diagonal between them, pushed outward from the straight edge (the shape is rounded).
  test("bulges outward from the straight edge between corners", () => {
    const diamond = [{ x: 0.5, y: 0.1 }, { x: 0.9, y: 0.5 }, { x: 0.5, y: 0.9 }, { x: 0.1, y: 0.5 }]
    const mid = startAreaMidpoint(diamond, 0)
    expect(mid.x).toBeCloseTo(1 - mid.y, 4) // on the line x + y = 1, as the edge's middle is
    expect(mid.x).toBeGreaterThan(0.7) // beyond the straight edge's middle (0.7, 0.3)
  })
})
