# web — the subtube web app

Svelte 5 single-page app built by SvelteKit 3 with `adapter-static`
(configured in `vite.config.ts`; there is no `svelte.config.js`), TypeScript,
plain CSS with brand tokens in `src/app.css`, bun, biome (double quotes,
2-space; `.svelte` files via biome's HTML support). Every page is prerendered:
`bun export` → `dist/`, published to GitHub
Pages at https://subtube.hafa.cc by `.github/workflows/web-deploy.yml`, started
by hand, which publishes `main` (custom domain set in the repo's Pages
settings; no CNAME file).

- `bun install`, `bun dev` (port 3000), `bun export`, `bun test`,
  `bun lint` (`svelte-kit sync`, `svelte-check`, `biome check`),
  `bun fmt`.
- `src/app.html` is the page shell; `src/routes/+layout.svelte` loads
  `app.css`; `src/routes/+page.svelte` is the app's page: the built page
  holds only its head tags and a `<noscript>` description, and
  `src/App.svelte` mounts in the browser. Every public page's title,
  description, canonical address and link-preview tags come from
  `src/components/PageHead.svelte` and `src/lib/site.ts`; `static/og.png` is
  the link-preview picture, and `static/robots.txt` and `static/sitemap.xml`
  list the public pages. SvelteKit's router has nothing to do: the app is one route and
  moves through its own `Router` (see `router.svelte.ts` below), so the dev
  console warns once that the page changes the URL itself.
- `bun scripts/icons.ts` regenerates `static/` and `src/lib/logo-drawing.ts`
  from `../design/icons/` (needs rsvg-convert and ImageMagick); the output is
  committed. `logo.svg` is `sub-play.svg`, for beside the name (fin and body
  centered, tower and bubbles above the line), and `logo-drawing.ts` is its
  shapes, which `Logo.svelte` draws; `icon.svg` and the PNG icons are
  `sub-play-centred.svg`, all of the logo centered, for where it stands
  alone; `favicon.svg` and `favicon-32.png`, the browser tab's, are
  `sub-play-centred-small.svg`, with one large bubble. In the collapsed
  sidebar, where the name is hidden, the logo is moved down to the same
  place and across to the middle of the rail, over the icons, and slides
  back beside the name as the rail widens.
- Dev sign-in: `bun export` in `../extension` and load its `dist` unpacked,
  as "SubTube (dev)". It has its own id (the `key` in `manifest.dev.json`), which `bun
  dev` talks to (`config.ts`); the store version stays installed beside it
  and answers only the site. An unpacked copy under another id needs
  `VITE_EXTENSION_ID=…` in `web/.env.local` and a restart of `bun dev`.
  The extension's redirect URI must be on the web OAuth client.

## Privacy policy, terms and support (`src/routes/(policy)/`, `InfoDialog`)

Their text is `../shared/pages/privacy.json`, `terms.json` and `support.json`, which every
client shows in its app; `lib/pages.ts` imports them (`INFO_PAGES`), splits
their `[label](url)` links out (`textParts`) and writes the date
(`updatedLabel`, "Last updated October 13, 2026"); `PageText.svelte` draws
the paragraphs and headed lists. Three routes, `privacy/+page.svelte`,
`terms/+page.svelte` and `support/+page.svelte`, draw them as pages, built to
`dist/privacy.html`, `dist/terms.html` and `dist/support.html` and served by
Pages at https://subtube.hafa.cc/privacy, `/terms` and `/support`; the dev
server serves them at those paths too. Their
shared `+layout.svelte` is the header and `src/policy.css` (its header logo
is sized in CSS by `Logo.svelte`'s rule), over `src/app.css` for the brand
tokens and theme; `+layout.ts` sets `csr = false`, so they are built as
plain HTML with no script but the theme script and render in any browser.

In the app they open over the page instead: `InfoLink` is a link to the
page (`privacyUrl`, `termsUrl`, `supportUrl` in `src/lib/config.ts`) whose plain click
sets `infoPage.open` (`lib/info-page.svelte.ts`), and `InfoDialog`, mounted
once in `App.svelte`, shows that page in a Bits `Dialog` (not portalled, no
scroll lock): the title, an "Open on the web" link to the website's page
beside it and Close, then the date and the text, which scrolls. Its
backdrop is at z-index 25: under the player in a wide window, over it in a
narrow one, as Settings is. A click with a modifier key still opens the
website's page. Setup's footer, the channel sidebar's foot, Settings and
the `GetApp` / `ExtensionRequired` footers have "Privacy policy", "Terms",
"Support", "Feedback", "Source code" and "Other devices" side by side,
wrapping when narrow; "Feedback" opens the project's GitHub issues
(`feedbackUrl`), "Source code" the repository (`sourceUrl`) and "Other
devices" the page below (`devicesUrl`), each in a new tab. Setup's sign-in screen has the line "By
signing in, you agree to SubTube's Terms and Privacy Policy." under its
button. Their wording is approved text; don't reword it.

## Other devices page (`src/routes/devices/`)

https://subtube.hafa.cc/devices says briefly what SubTube is and links to
every version of it: the App Store for iPhone and iPad and for Mac, the site
and the Chrome Web Store extension for Chrome, `/#beta` for Android. Every
app's "Other devices" ("Other Devices" on iPhone and Mac) link opens it, and
those two apps may not name Android themselves, so this page does. It is
plain HTML with no script (`csr = false`), so it works in any browser; its
footer has the other pages' links without its own.

## Android beta (`BetaDialog`, `lib/beta.svelte.ts`)

The Android app is in Google Play closed testing. `BetaDialog`, mounted once
in `App.svelte` and styled as `InfoDialog`, gives the two steps to join, as
links: the `hafa-beta` Google Group (`betaGroupUrl`, one group for every hafa
app), then the app's Play testing page (`betaTestingUrl`). It opens on
`betaDialog.open`, and when the address's hash is `#beta` at load or later
(hafa.cc links to https://subtube.hafa.cc/#beta); closing it drops the hash.
Android visitors get `GetApp platform="android"`, whose badge ("Join the
beta on Google Play") opens it where iPhone visitors get the App Store's;
the landing page's no-script links point at `/#beta`. There is no `/beta`
page.

## Delete page (`src/routes/delete/`)

https://subtube.hafa.cc/delete, the address the stores ask for: sign in and
delete the profile in any browser, with no extension. It is laid out as
`ExtensionRequired` and `GetApp` are: the brand over one card (a trash badge,
the title, the text, one button, and the footer's "Privacy policy", "Terms",
"Support", "Feedback", "Source code" and "Other devices", plain links to the website's pages), with the feed's Sunflower check disk once deleted. "Sign in with
Google" sends the browser to Google (`signInUrl` in `lib/web-sign-in.ts`:
the extension's web client, `oauthClientId` in `config.ts`, the app-folder
scope only, always the account chooser), which returns to the page with a
token after the `#`; the page takes it only when its `state` is the one it
kept in sessionStorage, keeps it in memory, and shows the account's address
from Drive's `about`. "Delete profile" is `deleteEverything`: every file in
the Drive folder, then Google's grant withdrawn; a file that can't be deleted
leaves the grant so the button can be pressed again. A device finds its file
gone at its next load and clears its own copy. The page's address
(`/delete` on the site and on `http://localhost:3000`) must be an authorized
redirect URI of that client. Its wording is approved text.

## YouTube attribution (`YouTubeAttribution.svelte`)

The text "Videos from YouTube", small and muted, a link to youtube.com; no
logo (YouTube's logo may not be drawn under 100px tall). `Feed` puts it after
the last card or the empty text of the feed and of a channel's page, not
during the first load's skeletons; `ChannelSidebar` puts it at its foot,
hidden in the rail.

## What decides the page (`src/App.svelte`, `src/lib/environment.ts`)

By user agent at load: phone/tablet (incl. iPadOS's desktop UA + touch) →
`GetApp` (iOS/iPad/Android); desktop Safari → `GetApp platform="mac"`; other
non-Chromium desktop browsers → `ExtensionRequired` (needs Chrome, links to
it); Chromium → `Shell`, told whether the extension answered a ping (a missing
extension is reported at once; the 3 s timeout only bounds one whose worker
is slow to wake). Chrome restores tabs after a restart before its extensions
are up, and has no way to ask whether they still are, so a browser the
extension has answered on before (`subtube.extensionSeen` in localStorage)
keeps pinging for up to 10 s (`detectExtension` in `lib/platform/detect.ts`)
with the loading `Logo` in the middle of the page; a page that still has no
`chrome.runtime` after 2 s reloads once (`subtube.extensionReload` in
sessionStorage, not again within 30 s) and gives up at once if it still has
none after that reload, and a wait that ends unanswered drops the mark, so the next load checks quickly. With the extension: first-run `Nux` until setup is done
for the account on this browser (`subtube.setupDone.<account>`, one mark per
account; signing out clears none), then `Feed`; signed out, Nux opens at its
first step, and an account with no mark here goes on through setup. Without it
there is no warning page: `Nux` runs, from its start or, when an account is
known or the extension's page sent it back, at its "Add the Chrome extension"
step. That step links to the Chrome Web
Store (`chromeWebStoreUrl`), pings every 1.5 s, and keeps Next disabled until
the extension answers; when it answers there with an account already signed in,
setup goes on by itself. A page can only message an extension that was there
when it loaded, so on coming back to the tab with no answer the step reloads
the page and reopens there (`subtube.setupAtExtension` in sessionStorage).
After sign-in, before "Choose channels", `Nux` loads the Drive folder: any
`device-*.json` of ANOTHER device there (`SyncStore.profileFound`, `hasProfile`
in `sync-merge.ts`) marks setup done and opens the feed. This device's own
file never counts, so a reload part-way through setup, after "Choose
channels" saved the switches, goes on with setup.

## Content-Security-Policy (`csp` in `vite.config.ts`)

Each built page carries a `<meta http-equiv="content-security-policy">` first
in its head (Pages can't send headers): SvelteKit writes it where
`%sveltekit.head%` stands in `src/app.html`, adding the hash of its own
inline start script. One policy for every page, the policy pages too. It
lets in the site's own files, the inline
theme script by its hash, `https://www.youtube.com` for the IFrame API script
and the player's frame, pictures from `*.ytimg.com`, `*.ggpht.com` and
`*.googleusercontent.com`, and requests to `https://www.googleapis.com`
(YouTube and Drive) and `https://oauth2.googleapis.com` (the delete page
withdrawing the grant); `'self'` covers the dev server's module scripts and its
reload socket, and `style-src` has `'unsafe-inline'` for the `style:`
attributes and the dev server's style tags. `src/lib/csp.test.ts` fails when
the theme script in `src/app.html` and its hash in `vite.config.ts` drift. A new host the app loads from (a picture
host, another API) must be added there.

## Loading

Stand-ins shimmer through the `.shimmer` class in `src/app.css`, which sweeps
a lighter band (1.4 s) across whatever is inside. Nothing is kept between
page opens (there is no feed cache), so the first load of a page always puts
`FeedCardSkeleton`s (`.skeleton-block` shapes, hidden from accessibility) in
the grid; setup's channel list loads as skeleton rows. A reload keeps the
previous cards, dimmed and inert, under a `.shimmer-band` overlay: a band
40% of the pane wide, black at 16% on a light page and white at 22% on a dark
one, as in the Apple apps, crossing in 1.4 s. The overlay lies over the
visible pane (`.pane` in `Feed`, around the scrolling `.content`), not inside
the grid: a band stretched over the grid's whole height never reaches the
window on a long feed. Both are still under `prefers-reduced-motion`. The
grid's `aria-busy` is what announces loading.

**Cards are drawn in parts.** `Feed` draws the first 60 (`CARD_CHUNK`) of
the page's items and 60 more whenever `.more`, a 1px strip after the grid,
comes within two pane heights of the pane (an `IntersectionObserver`; the
strip is made anew after each part, so one that still shows asks again).
Going to another page starts over at 60. The card of what the player plays
is always drawn, with every card before it, and stays drawn afterwards: the
player lies in it in a narrow window, auto-play scrolls to it and focus
returns to it. The heading's count and everything in `FeedController` are
of all the page's items, drawn or not.

A full load (not a channel fetched by itself, nor a channel page's own fetch)
also draws `LoadBar`: a 3px Sunflower bar laid over the top edge of `.center` (the heading, chips and cards), above the heading,
taking no room, as wide as `FeedController.loadProgress` (null when no load
runs). That is `loadFraction` in `load-progress.ts`: 0.05 from the start of
the load until the subscription list and Drive are read, then channels
finished (fetched, failed or skipped, counted by `fetchChannels`'
`onFinished`) over enabled channels, never under 0.05 and never going back
(a load that starts over after renewing its token keeps its place). The
width eases over 0.2 s (steps under `prefers-reduced-motion`); when the load
ends, however it ends, the bar goes to the end, fades over 0.3 s and leaves
the page 0.5 s after the end. It is a `role="progressbar"` with 0–100
values, named by the page's `h1`.

## Layout

- `src/lib/` — logic, ported from the old root `src/` and tested with `bun test`
  against `../shared/fixtures` (patterns, filters, merge, prune, Shorts, feed
  order, channel order, channel chips, settings, feed chips, groups, phrases, watch progress, the card swipe's rules, and every `device-files/` example against the JSON Schema via ajv).
  `bunfig.toml` preloads `scripts/test-svelte-modules.ts`, which compiles
  `.svelte.ts` modules so tests can drive `FeedController` (`feed.test.ts`),
  and gives them the browser's `svelte/reactivity` (bun would pick the
  server's, whose collections signal nothing).
  - `types.ts` — `ChannelFilter` is exactly the Drive file's filter: **no
    channelId/title/thumbnail** (the schema forbids them). `Channel` = YouTube's
    identity + `filter`.
  - `sync-merge.ts` / `sync-store.ts` / `drive.ts` — per-device Drive files.
    `setFilter(channelId, filter)` strips identity keys and keeps unknown ones;
    every write goes through `sanitizeDeviceFile` + prune. Unsent edits live in
    localStorage and go up after the next load. **Tabs of one browser are
    one device**: before it loads or uploads, a store takes
    in what another tab kept there (`absorbStored`, `mergeOwnCopies`: the
    entry saved last, of two saved at once the one seen in a load last), and
    `Session` passes the window's `storage` event to `storageChanged`, which
    takes in the copy the event carries; a store that wrote before it heard
    of the other tab's write then writes again, so storage has both. A
    write to localStorage itself reads nothing first. Saves
    run one tab at a time (`navigator.locks`), a save with no file id loads
    again first, and a load that finds several files under this device's
    name merges them into the first by id and deletes the rest, so two tabs
    never leave two files. A load downloads a file only when it changed:
    another device's by the listing's `modifiedTime`, this device's own
    unless that is still the time this store's last upload was answered
    with (`ownModifiedTime`). A Drive request Google refuses (401) renews the
    token once and runs again (`renew`, the constructor's fourth argument).
    `close()` stops uploads before the token can become another account's. An edit keeps unknown fields
    beside `at` (`editedEntry`); unsent edits go up again after the next
    load and when the tab is hidden; a Drive file of this device that this
    version can't read is never overwritten. `deleteProfile()` (Settings →
    "Delete profile") deletes every file in the Drive folder, this device's
    last, then the local copy; `Session.deleteProfile` also drops the
    account's setup-done mark, withdraws Google's
    grant (`revokeAccess`: the only place that does), signs out, and setup
    starts over. Another tab hears of it through the `storage` event and
    forgets the profile too. A store keeps in localStorage
    (`subtube.uploaded.<account>`) its uploaded file's id; a later listing
    without that file is looked at twice (`ownFiles`: the file asked for by
    its id, then the folder listed again, and never a listing asked for
    before one of this store's creates ended) before it means another device
    deleted the profile: the store wipes its copy, throws
    `ProfileDeletedError`, and the session goes back to setup, still signed in.
    A watched entry is written by `markedEntry` (a mark keeps the entry's
    `position` and its playlist's `video` and `progress`, an unmark drops
    them) or `playedEntry` (`position`, for a playlist also the `video`
    playing and the `progress` through it, with
    `watched` true only when the player reported the end);
    `SyncStore.setProgress` changes only that entry of the merged file
    (merging everything again only when another device's entry is as new)
    and starts an upload only when told to: then localStorage is written at
    once, and otherwise, for a playing video's 5-second saves, within
    `LOCAL_WRITE_DELAY_MS` (30 s) or at the next `flush()` (the tab hidden,
    the page going), `close()` or upload. `setFilter` saves through
    `editedFilter`, which drops a pattern that is not phrases.
    `FeedController.applyLoad` hands each full load's item ids to
    `SyncStore.noteLoaded`, which sets `seen` on this device's entries for
    them (`refreshSeen`, at most once a day per entry, `at` untouched), then
    drops its entries neither saved nor loaded for 30 days
    (`pruneDeviceFile`), and uploads only when either changed something. A
    load that some channels failed in still counts; a channel fetched by
    itself does not.
  - `progress.ts` — what a watched entry means: `isWatchedEntry` (marked, or
    a position in the last 10 seconds of a video longer than that),
    `resumePosition`, `progressFraction` (the card's bar), and
    `playlistStart` (the video of a playlist to start at and how far in: the
    entry's `video` when the player's list still has it, else the first), and
    `playlistProgress` (how far through a playlist the player is, by video
    count: what is saved as the entry's `progress` and fills a playlist's bar).
  - `phrases.ts` — `phrasesToPattern` / `patternToPhrases` (null = not
    phrases) / `phrasePatternOnly`. `compileFilter` applies a pattern only
    when it reads back as phrases.
  - `settings.ts` — the synced settings (`feedSort`, `channelSort`,
    `autoplay`, `timeChip`, `topicChips`, `groupChips`, and the channel list's own
    `channelTimeChip`, `channelTopicChips` and `channelGroupChips`) read out of the Drive files'
    `settings` map, which merges like the other maps; a missing or unknown
    value reads as the default and the entry is kept. The web app shows no
    chips over its channel list, so it reads `channelSort`,
    `channelTimeChip` and `channelTopicChips` and never uses or writes them,
    and writes `channelGroupChips` only when a group is renamed or deleted;
    they sync on untouched for the phone apps. `SyncStore.settings()` /
    `setSetting(name, value)` hold the raw entries; `FeedController.settings`
    is what the app reads, re-read after every load, and
    `FeedController.setSetting` changes one here and in Drive.
  - `text-order.ts` — the one case-insensitive compare (each code point
    lowercased alone, then code point order) behind the Title sort, channel
    names and chip labels.
  - `feed-order.ts` — `sortFeed`: the feed's seven orders (`FEED_SORTS`):
    Latest, Shortest and Title, the reverse of each (`oldest`, `longest`,
    `titleReversed`) and Random; `FEED_SORT_CHIPS` pairs each with its
    reverse, as the menu's sort chips show them. Every one ends
    newest first, then by id; a reversed order turns only its first key
    round, and items without a length stay last. Random sorts by an FNV-1a
    hash of seed and id; the controller picks a new seed at each full load
    and when asked (`FeedController.reshuffle`).
  - `chips.ts` — the chips row: the fifteen topics (`CATEGORY_NAMES`, by
    YouTube category id, kept on `Video.categoryId`; `topicLabel` is null for
    any other id, which gets no chip and matches nothing), the topic chips'
    order (`chipRow`), the filter editor's (`editorTopics`), what the time and
    topic chips keep (`chipFiltered`), and what a starting point marks
    (`startMarks`).
  - `setup-start.ts` — setup's starting point, applied channel by channel
    (`shared/fixtures/setup-start.json`): "Open my feed" keeps
    `{start, cutoff, channels}` in localStorage as
    `subtube.startFrom.<account>` (`pendingStart`: the choice, that moment
    and the channels then on; nothing for "All time"). Each time a
    channel's items are fetched in full, by a load or by itself,
    `applyStart` marks its items from before the cut-off less the span and
    takes it out of the record (`FeedController.markBeforeStart`); a channel
    that failed or was skipped stays until a later fetch, and the record is
    dropped once empty.
  - `storage.ts` — the one place that touches localStorage (`readText`,
    `writeText`, `readJson`, `writeJson`, `keysWith`); a read that fails
    finds nothing and a write that fails is dropped.
  - `errors.ts` — `ShownError`: an error whose message is the text shown
    (daily limit, missing permission, sign in again, the extension).
    `shownMessage(caught)` gives that message, and for
    anything else — a request that got no answer, a status Google answered
    with, an OAuth code — the one text "Couldn't reach Google. Check your
    connection and try again."; the detail goes to the console only. A
    sign-in the user calls off (`SignInCancelledError`) shows nothing.
  - `groups.ts` — groups of channels (`shared/fixtures/groups.json`): a
    group is a name in the `groups` of its channels' saved filters.
    `groupName` (typed text → name or null), `filterGroups`, `groupNames`
    (the groups that exist: named by a listed channel, in chip order),
    `groupKeptChannels` (what selected groups keep; null = everything) and
    `keptByBoth`, `chipTitle` (what a row's title shows), and the edits
    `setMembers` / `renameGroup` / `deleteGroup` / `saveGroup` (the editor's
    "Save"), which return a `GroupEdit`
    (changed filters by channel id + changed settings) and touch nothing.
    `FeedController.groups` is the chip list; `saveGroup` and
    `deleteGroup` apply an edit to `channels`, save its
    filters in one `SyncStore.setFilters` (over `savedFilters()`, which has
    the channels no longer listed too) and set the settings; a save counts
    only listed channels as members;
    `toggleGroupChip` selects, and `clearChips()` empties the feed row's
    groups and topics. A rename or delete follows through to
    `channelGroupChips` as well as `groupChips`, which keeps the phone
    apps' channel list selection right.
    The feed's groups filter `beforeChips` before `chipFiltered` (not on a
    channel's page) and count for `emptiedBySelection`. `keptByBoth` is
    used by the shared fixtures only.
  - `autoplay.ts` — `nextUnwatched`: what plays after an item ends.
  - `watched-mode.ts` — the watched chip: `modeFiltered` (Unwatched /
    Watched / All, plus the items that changed sides on screen; the chip
    offers only Unwatched and Watched),
    `autoplayAdvances` (not in Watched), `emptiedBySelection` (which empty
    text a page shows).
  - `playback.ts` — `Playback`: one item in one YouTube player, with no DOM:
    starts a video at `resumeAt` (with `loadVideoById`: `loadPlaylist` with
    one id reports no error when it can't play) and a playlist at `playlistStart` (the
    player only cues a playlist, so `ready` can read its videos and then
    start at one of them: with `playVideoAt`, since `loadPlaylist` hangs
    with no error when that video can't play, and with `loadPlaylist` only
    to start partway into a video), saves its position, and for a playlist the
    video playing (every 5 s on the
    device; with an upload on pause, on leaving and, at once, when the tab is
    hidden), marks it at the player's reported end and calls `onended`.
    A video the player reports an error for (`failed`, from the embed's
    `onError`) is over at once, unmarked, so what comes next plays as after
    any end. The embed stops at such a video in a playlist, so `failed`
    goes on with `nextVideo`, once per video; at the last one the playlist
    is over, also unmarked.
    A skipped video is never saved as the playlist's place.
    A playlist whose first video can't play reports that before any state,
    names none of its videos and then takes no other of them, so
    `onremake` has `PlayerFrame` make the player again with the `index`
    parameter (counted from 1) one further, until a video can play; its
    place is then looked up as usual. After `itemCount` videos, or 25 that
    can't play, the playlist is over, unmarked; that is also how one that
    can't be loaded ends. When `loadPlaylist` has reported nothing for two
    ticks (5 to 10 s), the player is made again at that same video, once:
    only a reported error skips a video, so a slow one is never skipped.
    About one player in a hundred comes without the playlist's videos and
    reports nothing at all; it is made again in the same way, three times at
    most.
    Nothing is saved for a live broadcast; a playlist is marked when its
    last video ends, and never by a position. `cover(true)` pauses it and `cover(false)`
    plays again what that paused; `ontoggle` reports a pause or play that
    was not `cover`'s. Tested with a fake player (`playback.test.ts`).
  - `player.ts` / `player.svelte.ts` — the one player, with no DOM
    (`player.test.ts`): `PlayerController` (`play`, `minimize`, `expand`,
    `enlarge`, `close`, `ended`, `routeChanged`, `pageChanged`, `cardLost`,
    and `isPlaying` / `inCard` for the cards) over the
    rules `nextInQueue`, `endOutcome`, `afterRoute`, and the boxes
    `largeBox`, `minimizedBox`, `cardHolds`, `clipped`. See "Playing"
    below.
  - `feed.svelte.ts` — `FeedController`: load (subscriptions + Drive in
    parallel → every enabled channel's items, applied in one go when the load
    finishes; meanwhile `Feed` greys out the previous feed), filtering, the
    chips (counted over the current page's items after the filters and the
    watched chip — `watchedMode`, kept for the visit only, not synced — then
    applied; the unwatched counts ignore them; `emptiedBySelection` is why
    an empty page reads "No videos for the selected filter." rather than "Nothing
    new. You're caught up."), the
    order (every passing item, in the `feedSort` order; a video that becomes
    watched or unwatched here stays until the next full load, filter edit,
    change of the watched, time, topic or group chips, or move between the
    feed and a channel page — not when the sort changes, nor when one
    channel's fetch lands),
    `autoplayNext` (the next unwatched item of the page, null with
    "Auto-play" off or in Watched), watched marks and progress (`watched` and `bars`
    are read from the store's entries with each video's length, a
    `SvelteSet` and a `SvelteMap` changed one id at a time, so a save
    redraws only that id's card;
    `recordProgress` saves the player's position, `resumeAt` is where a video
    opens and `playlistStart` where a playlist does), mid-load 401 silent retry, and reload
    on returning to the tab or when the browser is online again, both only
    while a load's error shows: a load that worked is run again only when
    asked (a load costs quota). Filter edits only re-filter; a channel that
    is on is fetched by itself only when something its filter needs is
    missing (`isMissing`: its mode's items never fetched or failed in the
    last load, or the Shorts list — see below), at most 6 at a
    time, and after a running load ends. Refresh also refetches the open
    page of a channel that is off. Such a page is fetched only once the
    first load is shown and no load runs (`ensureChannelItems`; a load's end
    asks again), so a channel never shows before the load says whether it
    is on. Any request whose token Google refuses
    renews it once and retries (`withToken` in `auth.ts`; the store's own
    for Drive), asking the extension for a token it has not handed out
    before; a full load starts over instead, keeping the channels it had
    fetched. A channel's own fetch that
    fails leaves the page as it is and shows the partial-results notice,
    not the error banner; a failure signing in fixes goes to the session
    (`needsSignIn`), which shows the banner with "Sign in". A silent
    renewal the extension says failed by itself (`signInRequired: false`,
    as without a network, or one that takes over 20 s) is a
    `RenewalFailedError`: an ordinary error that keeps the session, whose
    banner also has "Sign in" (`FeedController.signInMayHelp`); an
    older extension doesn't say, and is read as before. A sign-in whose
    Google window is closed tries a silent renewal for the account signed
    in before it counts as called off: Google's window can end on an error
    page after the sign-in in it worked. The empty text
    is not shown beside an error. `Prefetch` fetches
    the items of the channels `fetchOnly` names, 6 at a time, before the feed
    opens; a later `fetchOnly` keeps what is fetched or being fetched for
    channels still named (adding only the Shorts list when a filter has come
    to need it), queues the new ones, and takes the others out of
    the queue (they have no items there). The load that gets it through
    `handOffPrefetched` builds on what it has for each enabled channel
    (`completeItems`) instead of fetching it again.
    **Details asked for once**: `fetchUploads` asks `videos.list` only
    for the videos not in `known`, which the controller gives as
    `settledDetails` of everything loaded: the videos with a length that
    are not live or upcoming. A new video, a live or upcoming one and one
    whose length is not known are asked for at every fetch; a `Prefetch`
    knows none.
    **Shorts list only when needed**: `needsShorts(filter)` is uploads mode
    with Shorts on Hide or Only. Otherwise `fetchUploads` skips the `UUSH`
    request (`withoutShortsList`: a video that can't be a Short gets
    `isShort: false`, a candidate stays unjudged, so no "Short" tag).
    `ChannelItems.shorts` and the "shorts" mark in `fetchedModes` record
    whether the list was read; `completeItems` returns what is there when it
    `covers` the filter, asks for the Shorts list alone (`addShortsMarks`,
    one request, none without a candidate) when only that lacks, and fetches
    everything otherwise. Until the list arrives the Shorts gate hides the
    unjudged candidates. Only the Shorts gate in `filters.ts` and
    `FeedCard`'s tag read `isShort`. A channel whose Shorts list YouTube
    answers "not found" for has no Shorts; the extension's `/shorts/{id}`
    probe runs only when the list couldn't be read (`fetchShortIds` gives
    "failed": a 5xx again after one retry, or no answer). An uploads list
    answered "not found" is a channel with no uploads, not a failed channel.
    **Daily limit**: a 403 whose body has `error.errors[].reason`
    `quotaExceeded` or `dailyLimitExceeded` (`isDailyLimit`; not the
    per-minute `rateLimitExceeded`) is a `DailyLimitError`, whose message is
    the text shown ("SubTube has reached YouTube's daily limit. Try again
    after midnight Pacific time."). It is never retried and renews no token.
    In a load (`fetchChannels`) the channels not yet asked for are skipped
    and count as failed, what was fetched is shown, older items of the
    others stay, and the message replaces the partial-results notice; a
    `Prefetch` stops asking; the single-channel queue is emptied. Before the
    channels (subscriptions) it is the load's error, and setup's "Choose
    channels" shows it as its error.
  - `channel-order.ts` — the order of every channel list (the left sidebar;
    not setup's "Choose channels"). The sidebar is always in the
    `newestUnwatched` order (a `ChannelListOrder` that is not a `ChannelSort`,
    so never a value of the synced `channelSort` setting): on with something
    unwatched by newest unwatched item, then on with nothing unwatched by
    newest fetched item, then on with nothing fetched, off channels last.
    `orderChannels` is given `FeedController.unwatched`, the items the
    unwatched counts count, so a row with a count is always in the first
    block. Filters and watched marks do count for it, and only the held
    order below keeps an edit or a mark from moving a row. The `newest`,
    `name` and `unwatched` orders of the `channelSort` setting are the phone
    apps'; `compareChannelOrder` keeps them for the shared fixtures.
  - `channel-chips.ts` — `passingItems`: every fetched item, watched or
    not, of the kind its channel shows, that passes the filter of a channel
    that is on (`FeedController.listed`, through `passingCompiled` over
    `FeedController.compiled`, the channels' filters compiled once per change
    of the channels and shared with `passing`; those not watched are
    `FeedController.unwatched`, which the unwatched counts are counted from
    and the sidebar is ordered by). `chipKeptChannels` is what the phone apps' channel list
    chips keep; the web app has no such chips and runs it for the shared
    fixtures only.
  - **The shown order is held** (`HeldChannelOrder`, `inHeldOrder`): the
    sidebar sorts only when its "moment" changes, and between changes every
    row keeps its place while its count and dimming update (a channel the
    held order doesn't know goes after the known ones, in sorted order).
    The moment changes after each full load that is shown
    (`FeedController.loadCount`) and when the
    user goes somewhere (`whereabouts` in `Feed`: the page's channel, the
    player over the app opening or closing, Settings opening or closing, the
    narrow drawer opening or closing). So switching a channel off, a mark, a
    filter edit or a channel's own fetch landing moves nothing until then.
    Auto-play moving on inside the open player and a card playing in place
    are not going somewhere.
  - `session.svelte.ts` — account, token state, the account's `SyncStore`.
    The account is the Google account as Drive's `about` reports it
    (`Account`: `id`, its `permissionId`; `name`, `photo`, `email`), kept
    as `subtube.account` and brought up to date at each silent renewal. A
    Google account needs no YouTube channel of its own. Everything kept per
    account is filed under that id, through the key prefixes in
    `account-entries.ts`. Earlier versions filed it under the account's
    YouTube channel id: an account kept with its Google id is refiled when
    the session starts (`readAccount`, `moveAccountEntries`); one kept
    without is signed out, and at a sign-in, only while entries are still
    filed under a channel id (`oldAccountIds`), the account's own channel
    is asked for once (`fetchOwnChannelId`) and a match is refiled. An
    account with no channel, or a lookup that fails, changes nothing and
    the sign-in goes on.
  - `router.ts` / `router.svelte.ts` — `?channel=x&v=y|list=y`; the item
    is in the URL only while the player is large. Minimizing drops it by
    going back (`Router.close`), so Back from large minimizes, Back while
    minimized goes back a page with the player still there, and Forward
    onto the playing item makes it large again (`afterRoute`). Every entry
    the app makes carries in `history.state` how many of its entries lie
    before it (`depth`), which is how `close` knows it can go back, also
    after Back, Forward and a reload. A reload or
    a link with an item opens it large, also in a narrow window. Auto-play
    moves on with `replace`. A minimized player or one in a card is not in
    the URL, so a reload drops it. It works on the browser's History API
    directly, because the player needs each change at once, and writes its
    `depth` beside what SvelteKit keeps in the entry.
  - `platform/` + `auth.ts` — the extension bridge. Protocol types come from
    `../extension/src/protocol.ts` (type-only import; single source). A
    silent renewal names the account (`loginHint`, the address Drive gave at
    sign-in) and the token is checked to be that account's before it is
    used (`expectAccount`; `Session.owns` asks Drive's `about` for its
    `permissionId`), so with two Google accounts in the browser the app
    never works with the other one's token. The extension keeps one token
    for the browser, so a kept one that is another account's is asked for
    again as `fresh`. An interactive sign-in's token (`signIn`) is used by
    nothing until Drive has said whose it is: `Session.signIn` then changes
    the account, its store and the token (`useToken`) with no await between,
    and one that fails before that leaves the account and its token as they
    were and has the extension forget the new token (`discardSignIn`). A
    change of account forgets the last one's token and drops a renewal or a
    retry still running for it. `signOut` only forgets the token;
    `revokeAccess` also withdraws the grant.
  - `session.svelte.ts` also follows other tabs: the `storage` event for
    `subtube.account` signs this tab in, out or over to the other account.
  - `config.ts` — the extension's id and store links (TODO constants).
- `src/components/` — `Feed` is the signed-in app, laid out like the Mac app:
  `ChannelSidebar` on the left (the brand, which goes to the feed and
  refreshes; there is no Refresh button — clicking the row of the page
  already showing, Feed or a channel, refreshes it; the button beside the
  brand, drawn as a stack of videos, is "Hide channels" / "Show channels"; "Feed" with its unwatched count,
  under the "Channels" heading, which has no chips, every
  channel in `channel-order.ts` order: its name over "{n} unwatched" or
  "Off", off channels dimmed. A row is a `.row` box holding `.go`, the
  button that opens the page. The open
  page's row is Sunflower with ink text; in the rail a row is
  a 40px box around its icon, so the selected one's highlight stays inside); the feed or a channel's page
  (`?channel=`) in the middle under its heading (the name at 28px, then
  the video count at 14px on its baseline, after the pencil and × when they
  show; the name is cut before the count is, and the count is kept hidden
  but in place during the first load; at the right,
  on a channel's page, once the channel is loaded, "Filters" (named "Filters for {channel}"), which
  opens the details panel on its filters or closes it when it shows them,
  gold while it does, then the theme button and the account → `Settings`), with no line under it,
  and the feed's `ChipRow`; when the number of columns changes (the details
  panel opening or closing, the window resized) `glideOnReflow`
  (`grid-reflow.ts`) moves each card in the window from where it is drawn to its
  new place over 300ms, not under reduced motion; the cards scroll under both and fade out over
  their top 16px once scrolled (`.content.scrolled`). A page with nothing
  to show and nothing wrong (`showsEmptyState`) has, in the middle of the
  pane, a Sunflower disk with a check mark, the empty text as an `h2` and
  "Refresh". `ChipRow` (`ChipRow` is its `menu` snippet, which stays put, then the scrolling row: a divider, the round + chip "New group" (only when given `onnewgroup`: once the first load is shown, and not on a channel's page), the group chips in name order and the
  topic chips, with a second divider before the topic chips whenever the row has topics after a + chip or a group chip; it
  scrolls sideways with no scrollbar, fading out at an edge that hides
  chips). **The menu** (`FilterMenu`, the same on the feed and on a
  channel's page): a round chip with the sliders icon, named "Sort and
  filter", drawn selected while the time chip is not on "All time" or the
  watched chip is not on the mode a visit starts in
  (`DEFAULT_WATCHED_MODE`), and ringed like the account button while its
  drop-down is open. The drop-down is a box like Settings', placed against
  the row, open until a press outside it or Escape. Its first row: "Auto-play", a toggle;
  the time chip and the watched chip, which cycle and are drawn selected
  off their defaults. Under a rule, a chip for each of `FEED_SORT_CHIPS`,
  the active one selected: pressing another makes it active in the order
  it last showed (`lastShown`, kept while the page is open), pressing the active one turns it round
  ("Latest" / "Oldest", "Shortest" / "Longest", "Title A–Z" / "Title
  Z–A"), and "Random" pressed while active reshuffles. Every chip is `Chip` (a toggle, or a removable
  phrase, named "Remove {phrase}" to a screen reader) or `CycleChip` (shows
  the current choice, a press moves to the next; it is as wide as its widest
  label, and a screen reader hears what it sets first:
  "Sort: Latest", "Time: All time", "Show: Unwatched"; with `filled` it is
  drawn selected, and with `pressed` it is one of a set: `aria-pressed`, and
  a press while not pressed gives its current choice), both styled by `.chip` in
  `app.css`, the same box selected or not; `.chip.round` is the icon-only one. `FeedCard` draws a 4px Sunflower
  bar along the bottom of the thumbnail, `bars`' fraction wide; a watched card
  is dimmed (`.dimmed`: thumbnail and bar at half opacity, title lighter and
  grey), the card of what the player plays too, unless `dims` is off, which `Feed` sets while the
  watched filter shows only watched ones. **The bar marks**: `.mark`, a plain button beside the
  thumbnail button in `.picture` (not Bits' `Toggle`: its name changes with
  the state, "Mark watched" / "Mark unwatched", also its `title`), calls
  `onmark`, which `Feed` gives as `FeedController.setWatched` with the
  opposite of what the item is, so the card stays where it is and the
  counts change at once. The bar (`.track` with `.progress` in it) fills or
  empties over 0.2 s. In a wide window `.mark` is the bottom 18px of the
  thumbnail; under the pointer or keyboard focus the track turns grey and
  grows to 7px over 0.15 s (the hover only for a pointer that can hover; a
  touch gets no grey track). At 760px and narrower `.mark` is 44px high,
  22px over the thumbnail (which no longer plays there) and 22px over the
  text. Nothing moves under `prefers-reduced-motion`. **A swipe marks too**,
  at 760px and narrower only: `.card` has `touch-action: pan-y pinch-zoom`
  and pointer handlers (touch, pen and mouse) that follow `swipe.ts` —
  `swipeIntent` (after 10px, a swipe when twice as far sideways as upright,
  else the press is dropped), `swipeOffset`, `swipePasses` (a quarter of the
  card's width, either way). `.face` (everything in the card) follows the
  pointer over `.behind`, a strip with the eye icon and "Mark watched", or
  the crossed eye and "Mark unwatched", at the edge being uncovered, its
  text darker once the swipe would count. On release `.face` slides back
  over 0.2 s and a swipe that passed calls `onmark`; the click that ends a
  mouse swipe is swallowed. Under `prefers-reduced-motion` the card stays
  still and the release still marks. The bar button stays the screen
  reader's and keyboard's way (the web has no accessibility actions).
  The card of what the player is playing, in any
  place, has no `.mark` (the player's next position save would undo the
  mark): large or minimized it keeps the bar, which is then not a button,
  and in the card it has none; it doesn't swipe either. `.mark` is described by its card's title
  (`aria-describedby`). **In a wide window only** (over 760px), as on the
  Mac: left of the title the channel's picture (`picture`, a 28px `Avatar`
  in the button `.channel-picture`, which opens the channel; out of the tab
  order and hidden from screen readers, since the channel's name is that
  button for them; `Feed` gives null on a channel's own page, which has
  none), and, for a pointer that can hover, `.play` over the middle of the
  thumbnail while the pointer is on the card: a 44px Sunflower disk with
  the ink `play` icon, fading over 0.15 s (at once under
  `prefers-reduced-motion`), which never takes the press
  (`pointer-events: none`). The card that holds the player has neither.
  Under the title one
  line holds the channel name (cut with an ellipsis) and the date at the
  right (never cut; `shortDate`, with the year when it is not this year); `FeedCardSkeleton` is the same height as a card with a
  two-line title. `FilterEditor` on the
  right, opened by a channel row's "Filters" button (`toggleFilters` in
  `Feed`: that channel's page with the panel beside it, or the panel
  closed when it already shows that channel) and closed by its × or by
  going to the feed; there is no button for it in the heading. The panel
  runs the window's whole height, beside the heading. It edits the open
  channel's filter with no preview (the page beside it is the preview)
  under a header ("Filters" and the ×, with no channel name: the page beside it names it), in cards with no lines between rows:
  "Show in feed" alone, then "Videos" (Show, Shorts, Live, "Hide videos
  under", saved when the field is left or Enter pressed, not at each key; only Show for playlists), the phrases under their heading, and
  "Topics", each title above its card.
  `PatternFields` is the phrase input (Enter or a comma makes the typed
  phrase a chip, pressing a chip removes it, Backspace in the empty field
  removes the last), and "Topics" lists all fifteen as toggles for the
  filter's `topics`, hidden for playlists.
  **Titles while chips are selected** (`chipTitle`): with an existing group
  or a topic selected in the feed's row, the feed's `h1` shows the
  selected names joined with ", ", followed by a pencil "Edit group" (only
  with exactly one group selected) and an × "Clear" (`clearChips`). A
  channel's page keeps its name and gets only the ×, which empties
  `topicChips`. There is no clear chip in the rows.
  **`GroupEditor`** takes the filter editor's place in the right panel
  (`groupEdit` in `Feed`): the "New group" chip or the pencil opens the panel
  on it, each opening a fresh editor; it leaves when it closes itself or
  the page's channel changes. It
  fills the panel's height as a column: the heading "New group" or
  "Edit group", an `h2` like the filter editor's; the `.filter-group` card "Name"
  (no `maxlength`, which counts UTF-16 units, not code points: a name
  `groupName` refuses just disables "Save"); the card "Channels" with every listed channel by name with a `Switch`, in
  setup's `.channel-row` rows (now in `app.css`; only channels that are off
  are dimmed) — the rows are the only part that scrolls (there is no
  search field: the web app's channel list has none); then one row of
  `.button-compact` buttons (36px high, in `app.css`, for side panels):
  "Delete group" at the left for a group that exists (`.destructive`, with
  the trash icon; deletes at once and closes), "Cancel" (quiet) and "Save"
  (`.primary`) at the right (only the button saves, Enter in the
  name field does nothing). Everything is a local draft: nothing is
  written until "Save", which is disabled without a name and a switch on,
  calls `FeedController.saveGroup` (`saveGroup` in `groups.ts`: channels in
  and out and the rename as one `GroupEdit`, one save) and closes.
  "Cancel", opening another editor and leaving the page discard the draft.
  A name another group has merges into it. Selected chips change only by
  a rename or delete following through.
  `Switch` slides its knob with a transform and fades its track over
  0.15 s (not under `prefers-reduced-motion`); every switch in the app is
  that component (see "Controls"). A
  "Channels" button in the sidebar's header collapses the left sidebar to a
  rail of icons, and pins it open again from the widened rail; the rail only
  clips the full-width list, so no icon moves as it widens
  (remembered in localStorage as `subtube.sidebarCollapsed`); hover or
  keyboard focus widens the rail over the grid without reflowing it. Both
  sidebars animate over 200ms, not at all under `prefers-reduced-motion`.
  Under 1100px the right sidebar lies over the grid; under 760px the left one
  is a drawer opened from "Show channels" at the heading's left, sliding in over 200ms while its
  scrim fades.
  Playing: one player for the whole app. `PlayerController`
  (`player.svelte.ts`) holds what plays and where; `PlayerHost`, mounted once
  beside `.app`, draws it: one `position: fixed` box that is exactly the
  video's box, holding `PlayerFrame` (the YouTube embed, driving one
  `Playback`) keyed by item, so changing size or place never moves the
  iframe in the DOM and never reloads it. Three places:
  - **large** — over the dimmed app (`.dim`, a button that minimizes; `.app`
    is `inert` meanwhile), the widest 16:9 box that fits inside the margins
    with 37px kept above it for the bar (`largeBox`). It is a
    `role="dialog"` with `aria-modal` meanwhile. Escape (the box takes
    focus itself, since a cross-origin frame keeps its keys), a click on the
    dimmed area and Back minimize; none closes.
  - **minimized** — 356×200 at the window's bottom right, 16px from the
    edges (`minimizedBox`), with the app usable behind; `beside` moves it
    left by the details panel's 320px while that is open in a wide window.
    A window narrower than 388px gets the width it has, never under 200
    high. Meanwhile the page's scrolling `.content` gets `MINIMIZED_ROOM`
    (232px: the player and its margins) of padding after its last row, so
    the last cards scroll clear of it. Nothing else needs it: the channel
    list and the details panel are never under the player, and in a narrow
    window the drawer, the panel and Settings lie over it.
  - **card** — at 760px and narrower a card plays in place: `FeedCard`
    leaves its thumbnail box empty (`data-player-slot`) and the host lays
    the player over it, measuring it every frame and clipping to the
    scrolling pane (`data-player-view`). It never gets the frame below: it
    looks like its card with the video in it. When less than half of the box
    shows it minimizes (`cardLost`) and does not come back by itself. While
    something fills the screen (the embed's full-screen button), and for
    0.5 s after, the window's width and the card's box say nothing: the
    player stays in its card. A card whose
    thumbnail is under 200px high (two columns, 528–760px) can't hold a
    player, so it plays large.
  A card starts it large in a wide window and in the card in a narrow one,
  replacing whatever played. Leaving the page, the card leaving the list or
  the window widening minimizes a card's player (`pageChanged`); nothing but
  Close, and the end of a video with nothing next in a card, removes it. "Expand" makes
  a minimized player large in a wide window; in a narrow one it goes back to
  the page the video was started on (a new history entry), scrolls its card
  into view and plays there, or large when that page no longer lists it
  (in the one new entry, so Back returns to where Expand was pressed).
  **Frame** (large and minimized only, never in a card): at rest nothing of
  ours shows. While the user's last hover,
  click or tap was on the video or where the bar sits, `.frame` is drawn around the box (inset
  -37px/-1px, so the video neither moves nor resizes): a 36px bar with the
  title and "Expand" (minimized) or "Minimize" (large), then "Close"; it
  fades in and out over 0.15 s (not under `prefers-reduced-motion`).
  At rest `.frame` is still there, transparent, so the pointer where the bar
  sits brings it up without passing over the video first.
  It shows on `pointerover` of the video or of the frame, on the window's `blur` with the
  embed focused (the first click inside a cross-origin frame), when the
  player reports a pause or play that is not ours (`Playback`'s
  `ontoggle`), and while the keyboard's focus (`:focus-visible`) is on the
  player or one of the bar's buttons: large or minimized the player is a
  tab stop, and the bar's buttons come next. It
  goes on a scroll, on `pointerover`/`pointerdown` anywhere else (not
  while the keyboard is inside), and when
  the player changes place. Hiding it leaves the embed its focus, so
  YouTube's keyboard shortcuts keep working; a later click inside no longer
  blurs the window, and is seen by the hover before it or the toggle it
  makes. Nothing is ever put over the embed.
  **Covered**: every 250 ms the host asks `elementFromPoint` at nine points
  of the shown part of the box; anything of the page there pauses the video
  (`Playback.cover`), and a video paused that way plays again once clear.
  In a wide window the player is above everything (z-index 30), in a narrow
  one under the channel drawer, the details panel and Settings (11).
  **Next**: `play` keeps the page's list and watched chip as they were
  (`PlayQueue`); at the end `nextInQueue` is the next unwatched item after
  the ended one in that list, whatever page shows now (null with
  "Auto-play" off, or a list started in Watched), played in the place the
  player is in (`endOutcome`; a card not on the page → minimized, else its
  card is scrolled into view). With nothing next the large and the
  minimized player stay, stopped on the ended video, until Close or Expand;
  a card's player closes. A player opened from a link has no
  list and uses the page's `autoplayNext`.
  **Keys**: playing an item large or in a card, and Expand, give the box
  the focus, and YouTube's shortcuts pressed on the box or on nothing in
  particular (`document.body`) are carried out through the IFrame API
  (`player-keys.ts`: Space and K, the arrows, J and L, 0–9, Home and End,
  M, F, `<` and `>`, Shift+N and Shift+P), so they work without a click
  and Escape still reaches the page; a key on a button or a field is left
  to it. Inside the embed YouTube handles its keys itself. Focus returns to the card of
  what was playing when the large player minimizes or closes. Its accessible name is the video's title, else
  "Player". The embed's own button is the way to full screen
  (`allowfullscreen` is set on the frame).
  `Settings`, `Nux` (setup uses the app's own controls, never its own
  variants: `ChoiceRow` is shared with `FilterEditor`, the cards are
  `.filter-group`; its screens are intro, extension, sign-in, "Choose
  channels", "Shorts", "Where to start", done. "Choose channels" whose load
  failed shows the error with "Refresh", which loads again, or "Sign in"
  when only that helps. "Choose channels"' Next saves
  the switches and tells its `Prefetch` to fetch only the channels left on
  (nothing is fetched for a channel before that, so one turned off costs no
  quota; going Back and pressing Next again fetches only the newly-on
  ones), which runs under the later screens (the "Shorts" screen's Next calls it
  again, so a Hide or Only choice adds the Shorts lists) and is handed to
  the first feed load on "Open my feed"; the Shorts choice (the `shortsChoice` snippet) is saved on its
  own screen's Next; the starting point is kept per channel (`setup-start.ts`) and marks
  each channel's older items watched when that channel is first fetched; the list is in name order (`compareIgnoringCase`) and its search is `nameMatches`, case only;
  the sign-in screen's button is `GoogleButton`: Google's standard button, its four-colour mark on the neutral `--google-*` fill, stroke and text for a light and a dark page, never a Sunflower button),
  `ExtensionRequired`, `GetApp` (iOS/Android + Mac page). `Logo` takes the
  height of its body, which is four fifths of the line height of the name
  beside it (17.6px by the 18px name on its 22px line, 28.8px by the 30px
  one on its 36px line): the drawing is body / 0.4908 square with negative
  margins, so only fin and body take up room and the tower and bubbles rise
  above the line. It is an inline SVG. With `loading` (the sidebar's passes
  `feed.loading`) it plays `lib/logo-motion.ts`, a port of
  `design/icons/make.py`'s `motion()` and `bubbles()`: the play triangle rounds into a
  window that leaves by the nose, windows roll tail to nose, the two
  resting bubbles float off and puffs of three rise every two seconds; when
  the load ends the first window becomes the triangle again at the next
  half second and two last bubbles rise into the resting places. A load that begins during that ending plays from
  the start once it is over. Still under `prefers-reduced-motion`.

## Controls (Bits UI)

Behaviour (keyboard, focus, ARIA, state) comes from
[Bits UI](https://bits-ui.com) (`bits-ui`, pinned to an exact version); the
look is the app's own CSS. Each primitive is used through its `child`
snippet, so the element is written in our template, keeps the component's
scoped styles and is styled by the primitive's `data-state`. State is passed
with a function binding (`bind:checked={() => checked, (next) => …}`), so
the parent still owns it.

| Component | Primitive |
| --- | --- |
| `Switch` | `Switch.Root` + `Switch.Thumb` |
| `Segmented` (and `ChoiceRow` through it) | `RadioGroup`, horizontal: one tab stop, arrows move and choose |
| `Chip` with `pressed` | `Toggle` |
| the sidebar's "Channels" button | `Toggle` |
| `Settings` | `Popover` (`Popover.Root` and `.Trigger` in `Feed`, `Popover.ContentStatic` in `Settings`, not portalled, focus not trapped) |
| `FilterMenu` | `Popover`, the same way, all in the one component |
| "Delete your profile?" | `AlertDialog`, not portalled: it stays inside the Settings popover so it stacks under the player as before; its `Content` is inside its `Overlay`, which is the centring backdrop |
| `LoadBar` | `Progress` |

Plain elements, because no primitive fits: `CycleChip`, a removable `Chip`
and the "New group" chip (buttons that act, with no state of their own);
`ChipRow`'s scroller and dividers; `PatternFields`' phrase input; text and
number inputs; `Avatar` (Bits' hides the picture until a second copy has
loaded); the details panel and the channel drawer (not modal, always in the
page, moved by CSS); `PlayerHost`; tooltips, which are `title` attributes.

- A new control uses a Bits primitive when one fits, with the app's CSS.
- Every state change animates (0.15 s for controls, 0.2 s for panels) and is
  still under `prefers-reduced-motion`. Popovers and dialogs fade through
  the `.fades` class in `app.css`, which Bits waits for before unmounting.
- Bits sets `contain: layout style` on popover and dialog content, which
  would trap a `position: fixed` child and shifts text by a pixel; both
  elements here set `contain: none`.
- Nothing of Bits may be portalled over the player, lock scrolling or trap
  focus outside a modal dialog: the minimized player stays usable beside an
  open Settings popover.

## Gotchas

- Biome reflows Svelte markup and adds whitespace between inline nodes.
- Svelte `.svelte.ts` modules don't support TS parameter properties.
- Settings and the account button in the heading show the Google account's
  name, email and photo (`photoLink`; the name's first letter when it has
  none), which Drive's `about` answers under the app-folder scope (no email
  or profile scope is requested); the privacy policy says so. The policy
  also still lists the name and picture of the YouTube channel, which the
  app no longer reads.
- Sign out only forgets the account on this browser; Google's grant stays
  (other devices stay signed in, no consent screen next time), so an
  interactive sign-in always asks Google for the account chooser. Only
  "Delete profile" revokes.
