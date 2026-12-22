require "test_helper"
require "article_test_helper"

class Writing::ArticlesControllerTest < ActionDispatch::IntegrationTest
  include ArticleTestHelper

  setup { @article = make_article }
  teardown { delete_exif_files }

  test "the link opens the draft, and nothing may store or index it" do
    get writing_url(@article.token)
    assert_response :success
    assert_select "[data-article-editor-target=entry]", 3
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_match "noindex", response.headers["X-Robots-Tag"]

    get writing_url("wrong")
    assert_response :not_found
  end

  test "each box saves by itself, and only the writer's boxes" do
    patch writing_url(@article.token), params: { article: { title: "New title", state: "published", slug: "x" } }, as: :json
    assert_response :success
    assert_equal "New title", @article.reload.title
    assert_predicate @article, :draft?
    assert_nil @article.slug

    patch writing_url(@article.token), params: { article: { title: "x" * 81 } }, as: :json
    assert_response :unprocessable_entity
    assert_match "too long", response.parsed_body["error"]
  end

  test "a photo is shown without its EXIF, and other files are refused" do
    path = jpeg_with_exif
    assert_includes File.binread(path), "SecretCam"
    patch writing_url(@article.token), params: { photo: Rack::Test::UploadedFile.new(path, "image/jpeg") }, headers: { "Accept" => "application/json" }
    assert_response :success

    get response.parsed_body["photo_url"]
    assert_response :success
    assert_equal "image/jpeg", response.media_type
    assert_not_includes response.body.b, "SecretCam"

    patch writing_url(@article.token), params: { photo: Rack::Test::UploadedFile.new(StringIO.new("<svg/>"), "image/svg+xml", original_filename: "x.svg") }, headers: { "Accept" => "application/json" }
    assert_response :unprocessable_entity
  end

  test "a link that's switched off or replaced stops working straight away" do
    @article.update!(link_disabled_at: Time.current)
    get writing_url(@article.token)
    assert_response :forbidden
    assert_no_match "Sandbag 1", response.body
    patch writing_url(@article.token), params: { article: { title: "Sneaky" } }, as: :json
    assert_response :forbidden
    assert_equal "Best sandbags", @article.reload.title

    old = @article.token
    @article.replace_link!
    get writing_url(old)
    assert_response :not_found
    get writing_url(@article.token)
    assert_response :success
  end

  test "sending needs the permission box, then locks the article" do
    post writing_submit_url(@article.token)
    assert_predicate @article.reload, :draft?

    post writing_submit_url(@article.token), params: { rights: "1" }
    assert_redirected_to writing_url(@article.token)
    assert_predicate @article.reload, :submitted?

    follow_redirect!
    assert_select "[data-controller=article-editor]", 0
    assert_locked
    @article.update!(state: "published")
    assert_locked
  end

  test "an unfinished article says what's missing" do
    @article.update!(intro: nil)
    post writing_submit_url(@article.token), params: { rights: "1" }
    follow_redirect!
    assert_match "Write an introduction", response.body
    assert_predicate @article.reload, :draft?
  end

  test "the preview escapes the writer's words" do
    @article.update!(intro: "<script>alert(1)</script>")
    get writing_preview_url(@article.token)
    assert_response :success
    assert_match "&lt;script&gt;alert(1)", response.body
    assert_match "Sandbag 1", response.body
  end

  test "problems are added, moved and removed; private ones can't be forced in" do
    secret = make_problem("Secret", area: make_area("Secret Tor", published: false))
    post writing_entries_url(@article.token), params: { problem_id: secret.id }, as: :json
    assert_response :unprocessable_entity
    assert_no_match "Secret", response.body

    post writing_entries_url(@article.token), params: { problem_id: make_problem("Fourth").id }, as: :json
    assert_response :created
    assert_match "Fourth", response.parsed_body["html"]

    entry = @article.entries.reload.last
    post writing_move_entry_url(@article.token, entry), params: { direction: -1 }, as: :json
    assert response.parsed_body["moved"]
    assert_equal entry, @article.entries.reload[2]

    delete writing_entry_url(@article.token, entry), as: :json
    assert_response :success
    assert_equal 3, @article.entries.reload.size
  end

  test "one writer's link can't reach another's list" do
    other = Article.create!(writer_name: "Bob")
    patch writing_entry_url(other.token, @article.entries.first), params: { article_entry: { reason: "Mine now" } }, as: :json
    assert_response :not_found
    assert_equal "Reason 1", @article.entries.first.reload.reason
  end

  private

  def assert_locked
    patch writing_url(@article.token), params: { article: { title: "Changed" } }, as: :json
    assert_response :conflict
    patch writing_entry_url(@article.token, @article.entries.first), params: { article_entry: { reason: "Changed" } }, as: :json
    assert_response :conflict
    post writing_entries_url(@article.token), params: { problem_id: 1 }, as: :json
    assert_response :conflict
    assert_equal "Best sandbags", @article.reload.title
  end
end
