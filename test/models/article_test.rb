require "test_helper"
require "article_test_helper"

class ArticleTest < ActiveSupport::TestCase
  include ArticleTestHelper

  test "a draft saves unfinished, and says what's still to do" do
    article = Article.create!(writer_name: "Ann")
    assert_not article.submit!
    assert_includes article.missing_parts, "Add a title"
    assert_includes article.missing_parts, "List at least 3 problems (you have 0)"
    assert_predicate article.reload, :draft?
  end

  test "a finished draft is sent in once" do
    article = make_article
    assert_empty article.missing_parts
    assert article.submit!
    assert_predicate article, :submitted?
    assert article.rights_confirmed_at
    assert_not article.submit!
  end

  test "only problems on the public site can be listed, once each, up to the limit" do
    article = make_article(problems: 1)
    hidden = make_problem("Hidden", hidden: true)
    unpublished = make_problem("Secret", area: make_area("Secret Tor", published: false))
    unplaced = make_problem("Nowhere", location: nil)
    [ hidden, unpublished, unplaced, article.entries.first.problem ].each do |problem|
      assert_not article.entries.new(problem: problem).valid?, problem.name
    end

    article.reload
    19.times { |i| article.entries.create!(problem: make_problem("More #{i}")) }
    assert_not article.entries.new(problem: make_problem("One too many")).valid?
  end

  test "a problem hidden or deleted later drops out for readers but keeps the writer's words" do
    article = make_article
    first, second, third = article.entries.to_a
    first.problem.update!(hidden: true)
    second.problem.destroy!

    article.reload
    assert_equal [ third ], article.public_entries
    assert_equal "Reason 2", second.reload.reason
    assert_nil second.problem_id
    assert second.update(reason: "Still editable")
    assert_equal 2, article.missing_parts.grep(/no longer on the site/).size
  end

  test "deleting a whole crag with listed problems works" do
    article = make_article
    assert_nothing_raised { @article_area.destroy! }
    assert_equal 3, article.entries.reload.size
  end

  test "entries move up and down, and stop at the ends" do
    article = make_article
    a, b, c = article.entries.to_a
    assert b.move!(-1)
    assert_equal [ b, a, c ], article.entries.reload.to_a
    assert_not b.move!(-1)
    assert_not c.move!(1)
  end

  test "neither the private link nor the text is written to the audit log" do
    article = make_article
    article.update!(intro: "Something new")
    article.replace_link!
    article.submit!
    changes = article.audits.map(&:audited_changes)
    assert_no_match(/#{article.token}|Something new/, changes.to_json)
    assert_includes changes.last.keys, "state"
  end
end
