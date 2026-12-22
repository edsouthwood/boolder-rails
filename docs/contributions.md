# Contributions

How visitors send things in, and what reviewing them changes. Nobody needs an account to
contribute; article writers are invited and use a private link. Nothing a visitor sends changes the public site until an admin accepts it.

## The six kinds

| Kind | Model | Sent from | Accepting it |
|---|---|---|---|
| Problem contribution: GPS, a line drawn on a photo, start holds, not-in areas, or an unlisted problem | `Contribution` | `/mapping/...` (`Mapping::ContributionsController`) | `ContributionImporter` applies it (below) |
| Report ("Report a mistake") | `Contribution` with only a comment, name, email and maybe a problem | `/reports/new` (`ReportsController`), also offline | Nothing is applied; it's for the admin to act on |
| Photo of a boulder, no line | `PhotoContribution` | `Mapping::PhotoContributionsController` | `accept!` makes an undrawn topo in the area, ready for the workbench |
| New crag | `CragSuggestion` (+ any photos and problems sent with it) | `Mapping::CragSuggestionsController` | `accept!` makes an **unpublished** area and files the photos and problems into it; the problems stay pending |
| Guest article: a short text and a list of problems | `Article` + `ArticleEntry` | `/write/<token>` (`Writing::ArticlesController`), by invitation | See [Guest articles](#guest-articles) |
| Request for help (admin-made) | `ContributionRequest` | admin | Listed on `/mapping` so visitors know where help is wanted; closed when a contribution for that problem is accepted |

`Contribution`, `PhotoContribution` and `CragSuggestion` share the states
`pending` → `accepted` or `closed`. `ContributionRequest` is `open` or `closed`.

## Submission

- **Spam:** every public create action uses invisible_captcha (honeypot + 4-second minimum),
  and `config/initializers/rack_attack.rb` throttles by IP: 15 problem contributions or
  5 reports per 10 minutes. A tripped honeypot is dropped silently.
- **Who sent it:** name and email are optional. `RemembersContributor` keeps them in the
  session so the next form is filled in.
- **Areas:** only a published area can be named by id. An unknown crag goes in `area_name`.
- **Photos:** a visitor's photos from the last day are offered again (`RECENT_PHOTOS`), so
  several problems on one face land on one topo. Variants strip EXIF before display.
- **Positions** must be in Great Britain (`GreatBritain`, `InGreatBritainValidator`): a typed
  one outside is refused with a swap/minus-sign hint. A boulder photo's GPS outside it is
  dropped and the photo kept (`Mapping::PhotoContributionsController#assign_position`), so the
  visitor doesn't redo the single-use captcha. Nearer misses go on the admin Locations tab
  (`LocationCheck`).
- **Emails on submit:** staff get a "new contribution" email (`ContributeMailer`,
  `PhotoContributionMailer`, `CragSuggestionMailer`); the visitor gets an acknowledgement if
  they gave an email (not for reports). Problems sent with a crag suggestion are covered by the crag's emails.
  Staff recipients: `CONTRIBUTION_EMAILS`, else the `contribution_emails` credential.

### Reports

`ReportsController#create` answers HTML (redirect) for a plain form and JSON (201, or 422 with
`errors`) for `report_form_controller.js` and the offline queue in `offline_reports.js`.
Spam rejections come back as `errors: ["rejected"]` or `["too_fast"]` so the queue knows to
retry. Each report from the browser carries a `client_key`, made once per report: a key the
server already has is answered 201 without saving or emailing again, and a partial unique
index on `contributions.client_key` stops two copies arriving together. See
[offline.md](offline.md#reports-with-no-signal).

### Guest articles

A super admin invites a writer (Admin → Articles), which makes a private link. States:
`draft` → `submitted` → `published`.

- **The link is the key:** the token is looked up on every request, so switching a link off or
  replacing it works at once. Its pages are `no-store` and `noindex`, skip the service worker,
  and are kept out of Bugsnag and the audit log. Don't log or email it to anyone but the writer.
- **Publishing** (`Article#publish!`) needs a sent-in article with nothing missing, and sets the
  slug for good. Sending back and unpublishing both make it a draft, which the link can change.
- **No captcha here:** invisible_captcha's timestamp works once, which would break boxes that
  save themselves. The link does that job, with a rate limit on saves.
- **Only a draft can be changed by the writer.** Once it's sent in, what was reviewed is what
  gets published. A signed-in super admin can edit in any state, on the same pages.
- **Problems are links, not copies:** only public ones can be listed, and their names and grades
  stay up to date. One hidden or deleted later drops out for readers (`Article#public_entries`),
  but the writer's words are kept.
- **Text is plain:** always show it with `simple_format(h(...))`. Photos are only ever shown as
  variants, which strip EXIF (`VisitorPhoto`).

## Review (admin)

Queues: **Admin → Contributions**, **Photo contributions** and **Crag suggestions**.

- **Who may review:** a contribution's area decides it (`require_contribution_area_access`).
  One with no area at all, and every crag suggestion, is for super admins only. Photo
  contributions are scoped with `PhotoContribution.reviewable_by(current_admin_user)`. See
  [permissions.md](permissions.md).
- **Accepting a problem contribution** (`Admin::ContributionsController#update`, pending →
  accepted) runs inside one transaction, so a failure leaves nothing half-applied:
  1. `ContributionImporter#import!` sets the problem's GPS (if `apply_gps`, and only if it's in
     Great Britain: older contributions may hold a bad fix), then puts the
     line on a topo (if `apply_photo`). First match wins: the photo the admin picked
     (`merge_topo`, which gets an undrawn line to redraw there), the photo the visitor drew
     on, a topo with the very same file, or a new topo from the photo.
  2. The problem's open `ContributionRequest`s are closed.
- **Unlisted problems** need a real problem first: `create_problem` makes one (in a new
  unpublished area if needed, super admins only), then accept as usual.
- **Closing** (declining) needs no import. `bulk_close` closes several pending ones with one
  note; accepting is never bulk, because each needs its own photo, line and GPS decisions.
- **Emails on review:** accepted and declined emails go out only when the state actually
  changes, and only to visitors who gave an email.
- **Audit:** `reviewed_by` and the review time are stamped; models are `audited`.

## Rules to keep

- A contribution changes nothing public until accepted. Don't add side effects to `create`.
- An accept must stay atomic: wrap any new import step in the same transaction.
- A declined email must never go to someone whose contribution is already on the site
  (that's why bulk close skips non-pending ones).
- Any new public form needs invisible_captcha and a rack-attack throttle (not `/write/<token>`: see above).
- Update this doc, and `docs/admin_guide.md` if admins see a difference, in the same change.
