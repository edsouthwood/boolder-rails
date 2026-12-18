import { describe, expect, test } from "bun:test"
import { gradeColorExpression, gradeStrokeExpression, gradeTextColorExpression } from "map_layers"

const palette = { colors: [["#FFFFFF", ["3", "4"]], ["#00AA00", ["5"]]], unknown: "#999", outline: "#555" }

describe("grade expressions", () => {
  test("colour matches each grade to its palette colour, with a fallback", () => {
    expect(gradeColorExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#FFFFFF", ["5"], "#00AA00", "#999"])
  })

  test("with no palette every dot is the unknown grey", () => {
    expect(gradeColorExpression(null)).toBe("#878A8D")
  })

  test("pale dots get dark labels and an outline", () => {
    expect(gradeTextColorExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#333", "#fff"])
    expect(gradeStrokeExpression(palette)).toEqual(["match", ["get", "grade"], ["3", "4"], "#555", "rgba(0,0,0,0)"])
  })

  test("a palette with no white needs no outline", () => {
    expect(gradeStrokeExpression({ colors: [["#00AA00", ["5"]]] })).toBe("rgba(0,0,0,0)")
  })
})
