require "test_helper"
require "article_test_helper"

class Admin::ArticlesControllerTest < ActionDispatch::IntegrationTest
  include ArticleTestHelper

  PASSWORD = "correct horse battery"

  setup { @boss = AdminAccount.create!(username: "boss", password: PASSWORD, role: "super_admin") }

  def sign_in(username)
    get admin_docs_url, headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials(username, PASSWORD) }
  end

  test "inviting a writer makes a private link" do
    sign_in "boss"
    post admin_articles_url, params: { article: { writer_name: "Ann", title: "Roofs" } }
    article = Article.last
    follow_redirect!
    assert_select "input[readonly][value=?]", writing_url(article.token)

    post admin_articles_url, params: { article: { writer_name: "" } }
    assert_response :unprocessable_entity
  end

  test "the link can be switched off, on and replaced" do
    sign_in "boss"
    article = make_article
    patch switch_link_admin_article_url(article)
    assert_not article.reload.link_enabled?
    get writing_url(article.token)
    assert_response :success, "a super admin can still open it"
    patch switch_link_admin_article_url(article)
    assert article.reload.link_enabled?

    old = article.token
    post replace_link_admin_article_url(article)
    assert_not_equal old, article.reload.token
  end

  test "a super admin can edit an article that's been sent in" do
    article = make_article
    article.submit!
    sign_in "boss"
    get writing_url(article.token)
    assert_select "[data-controller=article-editor]"
    patch writing_url(article.token), params: { article: { title: "Tidied" } }, as: :json
    assert_response :success
    assert_equal "Tidied", article.reload.title
  end

  test "area admins can neither see articles nor edit ones that are sent in" do
    article = make_article
    article.submit!
    AdminAccount.create!(username: "local", password: PASSWORD, role: "area_admin", area_slugs: [ @article_area.slug ])
    sign_in "local"
    get admin_articles_url
    assert_redirected_to admin_root_url
    post admin_articles_url, params: { article: { writer_name: "Ann" } }
    assert_redirected_to admin_root_url
    patch writing_url(article.token), params: { article: { title: "Tidied" } }, as: :json
    assert_response :conflict
  end
end
