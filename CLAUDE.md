# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This App Does

Boolder is a Rails 8 web platform for discovering and mapping bouldering problems. It serves the Dartmoor fork of the original Fontainebleau-focused boolder.com. The app manages areas, boulder formations, climbing problems, circuits (themed collections), topos (guidebook images with drawn lines), community contributions, and map data.

## Commands

```bash
bin/setup          # First-time setup: bundle, db:prepare
bin/dev            # Development: Rails server + Tailwind CSS watcher (via Foreman)
bin/rails server   # Rails only (no Tailwind watch)

bin/ci             # Every check below, stopping at the first failure (config/ci.rb). Run before a PR
bin/rubocop        # Lint Ruby (rubocop-rails-omakase style)
bin/brakeman       # Security scan
bin/importmap audit  # JS dependency audit

bin/rails test                          # All tests
bin/rails test test/models/area_test.rb # Single test file
bin/rails test test/models/area_test.rb:42 # Single test
bin/jstest                              # JS unit tests (Bun, test/javascript/)
bin/jstest offline_reports              # One JS test file
```

**JS tests:** pure logic in `app/javascript/*.js` (geometry, drawing maths, the offline report queue,
saved areas, LiDAR) has Bun unit tests in `test/javascript/<module>.test.js`. A preload
(`test/javascript/setup.js`) gives them happy-dom's `window`, `localStorage`, `DOMParser` and
`FormData`; `jsconfig.json` maps importmap names to files, so add a line there for a new module.
Mock `fetch` per test; never let a test reach the network. When you change one of these modules,
add or update its test in the same change. Bun is only for tests: production still uses importmap.

CI (`.github/workflows/ci.yml`) runs rubocop, brakeman, importmap audit, the JS unit tests and the test suite (against a PostGIS service) on push.

## Architecture

**Stack:** Rails 8, PostgreSQL + PostGIS, Tailwind CSS, Stimulus + Turbo, Importmap (no Node bundler), Solid Queue/Cache/Cable, Kamal deployment.

**Multi-database setup** — four databases defined in `config/database.yml`:
- `primary` — all app data
- `cache` — Solid Cache
- `queue` — Solid Queue background jobs
- `cable` — Solid Cable (WebSockets)

**Core domain models:**
- `Area` — geographic bouldering region with PostGIS polygon bounds
- `Boulder` — polygon outline of a rock formation within an area
- `Problem` — individual climbing problem; belongs to boulder, optional circuit and topo line
- `Circuit` — ordered, color-coded collection of problems in an area
- `Topo` — guidebook image with an array of drawn `Line` records overlay
- `Line` — a polyline on a topo image identifying a problem
- `Poi` / `PoisRoute` — points of interest (parking, amenities) with routing
- `Contribution` / `ContributionRequest` — community mapping submissions with audit trail

**Geospatial:** PostGIS extensions via the `rgeo` / `activerecord-postgis-adapter` gems. Boulders and areas store geometries; viewport bounds are derived from boulder hull geometry. The `FACTORY` constant (initializer) creates RGeo point/polygon objects.

**Route structure** (`config/routes.rb`):
- Public routes have no locale prefix (English only); old `/en/...` and `/fr/...` addresses 301-redirect without it. Areas, problems, circuits, map, search, proxy
- `/mapping` — community contribution interface
- `/admin` — HTTP-basic-auth protected admin namespace (ActiveAdmin-style but custom controllers)
- `/api/v1` — deprecated JSON API (topos endpoint only)

**Admin section** lives in `app/controllers/admin/` and `app/views/admin/`. Access controlled via `ADMIN_USERNAME` / `ADMIN_PASSWORD` env vars or Rails credentials (`admin_accounts`). Accounts are `super_admin` or `area_admin` (limited to listed area slugs); admin controllers must guard writes with `require_area_access` / `require_super_admin` from `Admin::BaseController`. `test/controllers/admin/permission_rule_test.rb` fails for an admin controller with no guard; a controller that genuinely needs none goes in its `EXEMPT` list with the reason. The Mission Control jobs dashboard at `/jobs` reuses the admin login (super admins only) via `Admin::JobsBaseController`.

**JavaScript:** Stimulus controllers in `app/javascript/controllers/`. No build step — importmap handles JS dependencies. CDN imports include Chart.js and Exifr (EXIF reading from uploaded photos).

**Auditing:** All model changes tracked via the `audited` gem; audit log accessible at `/admin/audits`.

**Background jobs:** Solid Queue (runs in-process via Puma). Custom Rake tasks in `lib/tasks/` for data imports, Mapbox tile generation, popularity scoring, and OpenStreetMap sync.

## Environment

Development requires a `.env` file:
```
MAPBOX_DEV_ACCESS_KEY=<public token>
ADMIN_USERNAME=<username>
ADMIN_PASSWORD=<password>
```

Optional: `CONTRIBUTION_EMAILS` (comma-separated) sets who receives "new contribution" staff
alerts; falls back to the `contribution_emails` credential, then the Dartmoor team address.
`APP_HOST` (production) is the public address, default `bowda.rocks`; the old bowda.edsouthwood.com
is 301-redirected by Caddy.
`SUPPORT_URL` (or the `support_url` credential) is where the /support page's donate button links;
unset hides the button.

Development database is `dartmoor-dev` (PostGIS required). Production uses Docker + Kamal (`config/deploy.yml`), S3 for file storage, and PostGIS 16-3.5.

## Docs: read first, update in the same change

`docs/` holds the rules that span several files and are hard to work out from the code. Before
changing one of these areas, read its doc; when you change what a doc describes, update it in the
same commit (a stale doc is worse than none, because it's trusted):

- `docs/offline.md`: service worker caches and routing, area downloads, when saved copies count
  as out of date (`OFFLINE_FORMAT`), the offline report queue. Data on phones outlives deploys.
- `docs/contributions.md`: the five kinds of contribution, spam protection, what accepting does
  (`ContributionImporter`), review emails.
- `docs/permissions.md`: visitors, area admins and super admins; logging in; which guard to use
  in an admin controller; what visitors can't see.

`docs/admin_guide.md` (and its in-app copy, `app/views/admin/docs/index.html.erb`) is the
how-to for admins, not for code rules. Update it too when admins will notice a change.
