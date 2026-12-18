require "test_helper"

# The cache names live in app/javascript/offline_caches.js and nowhere else (docs/offline.md):
# a second copy would drift, and a service worker that disagrees with the page deletes
# everyone's saved areas.
class OfflineCachesTest < ActiveSupport::TestCase
  test "reads the four names from offline_caches.js" do
    assert_equal %w[app images map topos], OfflineCaches.names.keys.sort
    assert OfflineCaches.names.values.all? { it.match?(/\A[a-z]+-v\d+\z/) }
  end

  test "no other file writes a cache name out" do
    pattern = Regexp.union(OfflineCaches.names.values.map { |name| /["']#{Regexp.escape(name)}["']/ })
    copies = Dir.chdir(Rails.root) do
      Dir.glob("{app,config,lib,script}/**/*.{rb,erb,js,mjs}").reject { it == "app/javascript/offline_caches.js" }
        .select { |path| File.read(path).match?(pattern) }
    end
    assert_empty copies, "Import the names from offline_caches.js (or use OfflineCaches in Ruby) instead"
  end
end
