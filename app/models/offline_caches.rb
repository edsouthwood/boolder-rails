# The offline cache names, read from app/javascript/offline_caches.js so the service worker
# and the page scripts can't disagree (see docs/offline.md). Raises if that file stops
# holding CACHE_NAMES as one line of JSON.
module OfflineCaches
  SOURCE = Rails.root.join("app/javascript/offline_caches.js")
  LINE = /^export const CACHE_NAMES = (\{.*\})$/

  def self.names
    @names ||= begin
      json = SOURCE.read[LINE, 1] or raise "#{SOURCE} must define CACHE_NAMES as one line of JSON"
      JSON.parse(json).freeze
    end
  end
end
