require "test_helper"

class ServiceWorkerTest < ActionDispatch::IntegrationTest
  test "is served at /service-worker.js with this deploy's revision and the cache names" do
    get "/service-worker.js"

    assert_response :success
    assert_equal "text/javascript", response.media_type
    assert_includes response.body, "const SW_VERSION = #{AppRevision.current.to_json}"
    OfflineCaches.names.each_value { |name| assert_includes response.body, name.to_json }
    assert_no_match(/<%|%>/, response.body)
  end

  test "leaves guests' article drafts alone" do
    get "/service-worker.js"
    assert_includes response.body, "if (url.pathname.startsWith('/write/')) return"
  end

  test "isn't cached for a year like other public files, so a deploy reaches phones" do
    get "/service-worker.js"
    assert_no_match(/max-age=31536000/, response.headers["Cache-Control"].to_s)
  end
end
