require "test_helper"

class GradesHelperTest < ActionView::TestCase
  include AreasHelper
  include ProblemsHelper

  test "grade_range shows capitals" do
    assert_equal "4–6B", grade_range([ Problem.new(grade: "6b"), Problem.new(grade: "4"), Problem.new(grade: nil) ])
    assert_equal "7A+", grade_range([ Problem.new(grade: "7a+") ])
    assert_nil grade_range([ Problem.new(grade: nil) ])
  end

  test "grade dropdowns show capitals and submit the stored grade" do
    assert_includes grade_options, [ "6B+", "6b+" ]
    assert_equal Problem::DISPLAY_GRADE_VALUES, grade_options.map(&:last)
  end
end
