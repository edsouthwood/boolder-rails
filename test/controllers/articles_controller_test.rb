require "test_helper"
require "article_test_helper"

class ArticlesControllerTest < ActionDispatch::IntegrationTest
  include ArticleTestHelper

  def published(**attributes)
    make_article(**attributes).tap { |a| a.submit! && a.publish!(reviewed_by: "ed") }
  end

  test "with nothing published, /articles goes to the beginner's guide for now, and nothing links to it" do
    make_article.submit!
    get "/articles"
    assert_response :found
    assert_redirected_to beginners_guide_url
    get root_url
    assert_select "a[href=?]", "/articles", 0
  end

  test "a published article is listed, linked and shown" do
    article = published
    get "/articles"
    assert_response :success
    assert_select "a[href=?]", "/articles/best-sandbags"
    get root_url
    assert_select "footer a[href=?]", "/articles"
    assert_select "a[href=?]", "/articles/best-sandbags"

    assert_difference -> { PageView.where(kind: "article").sum(:views) }, 1 do
      get "/articles/best-sandbags", headers: { "User-Agent" => "Mozilla/5.0 Firefox/140", "Sec-Fetch-Mode" => "navigate" }
    end
    assert_response :success
    assert_select "h1", "Best sandbags"
    assert_select "ol > li h2", 3
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/articles/best-sandbags"
    assert_no_match article.token, response.body
  end

  test "a problem hidden since publishing drops out, and the rest are renumbered" do
    article = published
    article.entries.first.problem.update!(hidden: true)
    get article_url(article.slug)
    assert_no_match "Sandbag 1", response.body
    assert_no_match "Reason 1", response.body
    assert_select "ol > li h2", 2
    assert_select "ol > li h2 > span:first-child", "1."
  end

  test "drafts, sent-in and unpublished articles are not found" do
    article = published
    article.unpublish!(reviewed_by: "ed")
    get article_url("best-sandbags")
    assert_response :not_found
    article.submit!
    get article_url("best-sandbags")
    assert_response :not_found
  end

  test "the writer's words and private details are safe on the public page" do
    published(intro: "<img src=x onerror=alert(1)>", writer_email: "ann@example.com", writer_note: "Between us")
    get "/articles/best-sandbags"
    assert_match "&lt;img src=x", response.body
    assert_no_match(/ann@example.com|Between us/, response.body)
  end

  test "the fixed article pages still work" do
    get "/articles/beginners-guide"
    assert_response :success
    get "/articles/top-areas"
    assert_redirected_to "/dartmoor"
  end

  test "the sitemap follows publishing and unpublishing" do
    article = published
    get "/sitemap.xml"
    assert_match "/articles/best-sandbags<", response.body
    article.unpublish!(reviewed_by: "ed")
    get "/sitemap.xml"
    assert_no_match "/articles", response.body
  end
end
