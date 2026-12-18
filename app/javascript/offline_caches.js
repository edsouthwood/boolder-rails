// The names of the four Cache Storage caches that hold everything kept for offline use
// (see docs/offline.md). This file is the only place they are written down:
// - the service worker (app/views/pwa/service-worker.js.erb) gets them through OfflineCaches,
//   which reads this file, so keep CACHE_NAMES on one line, as plain JSON;
// - offline_areas.js and offline_status_controller.js import them;
// - script/offline_check.mjs imports this file.
//
// Renaming one makes the service worker delete the old cache on its next activation, which
// deletes every saved area on every phone. Don't, unless stored copies can't be read; to make
// phones refetch, bump Area::OFFLINE_FORMAT instead.
export const CACHE_NAMES = {"app": "app-v1", "topos": "topos-v1", "map": "map-v1", "images": "images-v1"}
