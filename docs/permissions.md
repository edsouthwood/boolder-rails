# Permissions

Who can see and change what, and which check to use. Visitors never sign in. Only admins
have logins, and there are two roles.

## Who is who

| Who | How they're recognised | Can |
|---|---|---|
| Visitor | No admin session | See published content; send contributions and reports (see [contributions.md](contributions.md)) |
| Invited writer | The token in their private link, `/write/<token>`: no login | Change their own article while it's a draft (see [contributions.md](contributions.md#guest-articles)) |
| Area admin | Admin login, `role: area_admin`, a list of area slugs | Edit and review only in their areas; can't create or delete areas |
| Super admin | Admin login, `role: super_admin` | Everything, including accounts, audits, stats, jobs (`/jobs`), new areas, crag suggestions and guest articles |

`AdminUser` is the object every check asks (`super_admin?`, `can_access_area?(slug)`,
`accessible_area_slugs`, which is nil for "all"). `current_admin_user` builds it in
`Admin::BaseController`. Renaming a crag's slug updates every account that lists it
(`Area#move_admin_access`); the credentials list has to be changed by hand.

## Logging in

`Admin::BaseController#authenticate` (HTTP basic auth on first visit, then a session):

- **Accounts:** `AdminAccount` rows (Admin → Accounts) once an enabled super admin exists
  there. Until then, and as a way back in, the `admin_accounts` credential, or
  `ADMIN_USERNAME` / `ADMIN_PASSWORD` (treated as a super admin).
- **Session:** lasts `ADMIN_SESSION_LIFETIME` (14 days). Changing or resetting a password bumps
  `session_version`, which signs out every other browser. A disabled account loses access at
  once. At least one enabled super admin must always remain (`keeps_a_super_admin`).
- **Lockout:** 10 wrong passwords per IP in 15 minutes, then a plain page saying why
  (`MAX_LOGIN_FAILURES`, `LOGIN_FAILURE_WINDOW`).

## Checks in admin controllers

Every controller in `app/controllers/admin/` inherits `Admin::BaseController`, so it needs a
login. Signed in is not enough: an area admin must be kept to their areas.

| Situation | Use |
|---|---|
| Super admins only (accounts, audits, stats, new areas, crag groups) | `before_action :require_super_admin` |
| An action on one area's data | `require_area_access(area.slug)`, usually in a `before_action` lambda after the record is loaded |
| A record shared by several areas (a parking spot) | Check every area it serves: `Poi#editable_by?` lets an area admin rename or move a spot only if all its crags are theirs |
| A list or queue across areas | Scope the query to the account, as `PhotoContribution.reviewable_by(current_admin_user)` does, or filter by `accessible_area_slugs` |
| Showing or hiding a button | `current_admin_user.super_admin?` / `can_access_area?(slug)` in the view; the controller must still check |

Both `require_*` methods redirect to the admin home with a flash, rather than raising.

`test/controllers/admin/permission_rule_test.rb` fails for an admin controller with none of
these checks. A controller that genuinely needs none (the login page, the guide, your own
password) goes in its `EXEMPT` list with the reason. It checks each controller has a guard,
not each action, so still guard every write.

## What visitors can't see

| Hidden thing | Rule | Where it's enforced |
|---|---|---|
| Unpublished area | Its pages, problem pages, mapping pages and offline download are a 404 unless an admin is signed in | `hide_unpublished_area(area)` in `ApplicationController` |
| Unpublished area's old address | A 404 too: a redirect would show that it exists | `OldSlug.visible_record` |
| Hidden problem or boulder | Left out of public lists, maps and counts | `Problem.shown`, `Boulder.shown` scopes |
| Article that isn't published | Only its private link, or a super admin, can open it | `Writing::BaseController` |
| Unpublished topo | Its photo isn't served publicly, and its lines don't appear | `Topo.published`, `Line.published` |
| Map data and offline downloads | Published areas only, shown problems only | `MapDataController`, `Areas::OfflineDataController` |

Public pages use `admin_session?` to add admin extras (edit links, unpublished search
results). It is true only for a valid, unexpired admin session.

## Rules to keep

- New admin controller: inherit `Admin::BaseController` and add a guard, or an `EXEMPT` entry with its reason.
- New public query: start from `published` / `shown` scopes, never `Area.all` or `Problem.all`.
- New public page for an area or problem: call `hide_unpublished_area` first.
- `/admin` is never intercepted by the service worker (see [offline.md](offline.md)); keep it that way.
- Update this doc, and the admin guide's "Permission levels", in the same change.
