module AreasHelper
  def use_case_card(title:, color:, &block)
    render(
      partial: "areas/index/use_case_card",
      locals: { title: title, color: color, block: block }
    )
  end

  # "4–6B" from a set of problems: easiest to hardest grade, nil if none is graded
  def grade_range(problems)
    graded = problems.map(&:grade).select { |grade| Problem.grade_rank(grade) }.uniq
    return if graded.empty?

    easiest, hardest = graded.minmax_by { |grade| Problem.grade_rank(grade) }
    Problem.grade_label(easiest == hardest ? easiest : "#{easiest}–#{hardest}")
  end
end
