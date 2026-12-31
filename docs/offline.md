# Offline

How Bowda keeps working with no signal: what is stored on the phone, where, and what to
change (or not) when you touch it. **Data on phones outlives any deploy**, so a mistake here
can't be fixed by redeploying. Prefer changes that copies already saved still work with.

The code is in four places that share the same caches and localStorage keys:

| File | Owns |
|---|---|
| `app/views/pwa/service-worker.js.erb` | The service worker (SW): which requests are served from which cache. Served at `/service-worker.js` by `Rails::PwaController` |
| `app/javascript/offline_caches.js` | The cache names, the only place they're written |
| `app/javascript/offline_areas.js` | "Save map & photos for offline": downloads, updates, removal, sizes, offline search |
| `app/javascript/offline_reports.js` | "Report a mistake" with no signal: the report queue |
| `app/javascript/controllers/offline_status_controller.js` | The `/offline-status` debug page |

End-to-end check: `script/offline_check.mjs` (needs a running server; see its header).
Unit tests: `test/javascript/offline_areas.test.js`, `test/javascript/offline_reports.test.js`.

## The four caches

The names are written only in `app/javascript/offline_caches.js`. The service worker gets them
through `OfflineCaches` (Ruby reads that file when rendering the worker), and `offline_areas.js`,
`offline_status_controller.js` and `script/offline_check.mjs` import it.
`test/models/offline_caches_test.rb` fails if a name is typed anywhere else.

| Cache | Holds | How it's filled |
|---|---|---|
| `app-v1` | HTML pages: browsed pages, and each saved area's area page, boulders page, problem pages, map page, home, "My downloads", report form | Network-first (3.5 s timeout), and by area downloads |
| `map-v1` | Map overlay GeoJSON, OpenFreeMap style/tiles/glyphs/sprites, CDN map libraries, and every `/assets/` file | Cache-first for assets and map hosts; network-first for GeoJSON |
| `topos-v1` | Topo photos (`/proxy/topos/...`) | Cache-first, and by area downloads |
| `images-v1` | Other photos (Active Storage proxy URLs: area covers etc.) | Cache-first |

**Downloads and browsing share these caches.** A saved area's pages sit in `app-v1` next to
pages the phone merely visited. So:

- `/area-labels.geojson` also has one point per crag group (`kind: "group"`, id
  `group-<id>`); grouped crags carry `groupId`. Offline search lists a group only if its page
  was visited.
- It also holds the crag and group hulls (`CragHulls`): polygons with `kind: "hull"` /
  `"groupHull"`, ids `hull-<id>` / `grouphull-<id>`, and no `path`. Offline search takes Point
  features only. A hull and its point carry `shapeZoom`; a phone with an older cached copy has
  no `shapeZoom`, so it simply keeps showing circles until the file refreshes (network-first).
- A crag group's page (`/dartmoor/bovey-woods`) is in no area download: it's only there
  offline if the phone visited it. Its crags are saved one by one, as before.
- **Never rename a cache to "clear" it.** On `activate` the SW deletes every cache not in
  its list, which deletes everyone's saved areas. Users must then save each area again.
  Rename only when stored copies genuinely can't be read, and say so in the PR.
- `SW_VERSION` is the deploy's git revision (`AppRevision`), shown on `/offline-status`. It
  changes every deploy, so every deploy installs a fresh worker (`skipWaiting` +
  `clients.claim`). That clears nothing: the cache names stay the same.

## What the SW does with each request

In order (first match wins), GET only:

1. `/admin` and `/<locale>/admin`: not intercepted (online-only; basic auth must reach the browser).
   Nor is `/write/*` (a guest's article draft): an old cached draft would look like lost work.
2. `?sw-bypass=`: not intercepted. Downloads and the report queue use it to get a fresh copy.
3. OpenFreeMap and CDN hosts (`MAP_ASSET_HOSTS`): cache-first into `map-v1`.
4. Other hosts: not intercepted.
5. `/assets/*`: cache-first into `map-v1` (fingerprinted, so a URL never changes meaning).
6. `/map-data.geojson`, `/area-labels.geojson`: network-first, else cached, else an empty FeatureCollection.
   Map-data holds problems, boulder outlines, parking points (`kind: "parking"`, since
   OFFLINE_FORMAT 6) and suggested approach lines (`kind: "approach"`, since 7).
   Outlines that are faces of one rock carry a shared `rockId` and aren't drawn; the rock's
   joined-up shape comes as a polygon with `kind: "rock"`. Older saves have neither and draw the
   faces, so `OFFLINE_FORMAT` didn't change (grouping outlines marks the area out of date anyway).
   A problem on a boulder also carries `onBoulder`, `boulderPath` and `boulderProblemCount` (since 8),
   for the popup that lists overlapping dots; without them the popup just has no boulder link. Only problems carry `name`/`path`/`id`, which offline search and the report
   form read; anything else added to map-data must stay off those keys.
7. `/proxy/topos/*`: cache-first into `topos-v1`.
8. Active Storage proxy URLs: cache-first into `images-v1`.
9. HTML (navigations and Turbo visits): network-first into `app-v1`; offline, the cached page,
   else the built-in "You're offline" page listing saved areas. Map pages and the report form
   also match ignoring the query string (`?pid=`, `?problem_id=`).

Pages cached under old `/en/...` addresses are still found (`legacyPath` / `legacyUrl`).

## Saving an area

The area page's button (`offline_download_controller.js`) calls `downloadArea`, which:

1. Fetches `/<area>/offline-data` (`Areas::OfflineDataController`): topo URLs, problem page
   URLs, bounds, and `version`.
2. Caches topos, problem pages, the area and its boulders page (`boulders_url`), map, home, "My downloads", `/offline-status` and report pages, the assets the map
   page loads, the overlay GeoJSON, and the base map for the area's bounds. The style and
   TileJSON are fetched fresh: OpenFreeMap tile URLs contain a dated snapshot that rotates.
3. Writes `localStorage["offline_area_<slug>"]`: name, path, version, the URLs it cached
   (`cachedUrls`, `problemUrls`, `pageUrls`, `mapKeys`), bounds and failure counts.
4. Re-downloads other saved areas' tiles if the snapshot moved on, then deletes tiles no
   saved area uses.

Essentials failing (pages, style, TileJSON) aborts the save; single tiles failing are only counted.

**Removing** an area deletes only the URLs no other saved area lists. Shared files (the
style, low-zoom tiles, app assets) stay.

**Renaming an area's slug** leaves copies saved before it under the old slug and addresses. They
still open offline, but no longer offer "Update", and the area shows as not saved under its new
slug. Old addresses redirect when online (`OldSlugsController`). Nothing moves the saves across.

## When saved copies count as out of date

`Area.offline_versions` fingerprints everything a save contains (problems, boulders, parking
routes and their spots, lines, topos and their photos, the cover, the area's `updated_at`) plus
`Area::OFFLINE_FORMAT`.
When the server's fingerprint differs from the saved `version`, the area shows "Update".

- Data edits change the fingerprint by themselves.
- **Bump `OFFLINE_FORMAT`** when the *shape* of saved data changes (new fields the offline
  pages rely on, new pages saved with an area). Every saved area then offers an update, and
  nothing is deleted. This is the safe way to make phones refetch, not renaming caches.

## Reports with no signal

`offline_reports.js`: a report that can't be sent is kept in `localStorage["queued_reports"]`
and sent from any later page with a connection (`application.js` calls `flushQueuedReports`).
Every send first loads a fresh `/reports/new` (invisible_captcha needs a real session
timestamp and spinner), waits 4.5 s, then posts asking for JSON. A send the spam check turns
down is kept and retried, up to five times. Each report carries a `clientKey`, made once when
the form creates it, so a retry whose first reply was lost is recognised by the server and
saved once (see [contributions.md](contributions.md#reports)).

## Checklist for a change here

- New page or data needed offline: add it to the download, and bump `OFFLINE_FORMAT`.
- New request type: decide its SW rule and cache, and add it to the list above.
- Renaming a cache or changing the localStorage keys: don't, unless saved copies can't be read.
- Run `bin/jstest`, and `script/offline_check.mjs` against a local server.
