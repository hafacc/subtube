# apple/ — subtube for macOS and iOS

One Xcode project, `SubTube.xcodeproj`, committed and opened directly (no
generator). One target and one shared scheme, both `SubTube`, build the Mac
app (macOS 15+, native, not Catalyst) and the iPhone app (iOS 18+; iPhone
only, so an iPad runs it at phone size: there is no iPad layout),
bundle id `cc.hafa.subtube`, signing automatic with the team in
`Config/Signing.xcconfig`. The target depends on the local Swift package
`SubtubeCore`, whose tests run from the scheme (⌘U) or `swift test`.

The project uses folder-synced groups: every file under `App/Shared`,
`App/macOS`, `App/iOS` and `App/Resources` is in the target automatically.
Add files on disk; don't add groups or file references in Xcode.
`App/macOS` compiles only for macOS and `App/iOS` only for iOS: the target's
`EXCLUDED_SOURCE_FILE_NAMES[sdk=…]` leaves the other folder out, its files
and those one folder down (the patterns' `*` stops at a `/`, so a deeper
folder needs one more pattern). Settings that differ by platform are
`[sdk=macosx*]` / `[sdk=iphone*]` conditionals on the target.

Outside `Config/`, the one file reference is `pages`, a folder reference to `../shared/pages`
in the target's resources, so both apps bundle the privacy policy, the
terms and the support page from there as `pages/privacy.json`,
`pages/terms.json` and `pages/support.json`; no copy is
kept here.

`App/Resources/PrivacyInfo.xcprivacy` is the privacy manifest for both apps:
no tracking, no collected data, and the two required-reason APIs the code
uses — `UserDefaults` (CA92.1) and the system uptime the player's save timer
reads (35F9.1). A new use of such an API needs its line there.

`Config/` holds what must stay out of the synced folders (the macOS
entitlements, `Info-macOS.plist`, `Info-iOS.plist`, `Versions.xcconfig`,
`Signing.xcconfig`) and `make-icons.sh`. The two Info plists carry only the
keys one platform has (app category; launch screen and orientations) and are
merged into the generated Info.plist; as conditional `INFOPLIST_KEY_`
settings those keys would also land, empty, in the other platform's plist.
`Versions.xcconfig` is the project's base configuration and includes
`Signing.xcconfig`; neither `MARKETING_VERSION` nor `DEVELOPMENT_TEAM` is in
the pbxproj.

## Layout

- `SubtubeCore/` — everything below the UI, platform-neutral: models
  (`ChannelFilter` keeps the stored filter object so unknown fields survive;
  its `regex` reads as empty when the stored pattern isn't phrases, and a
  save then writes it as empty; `topics` are category ids; `Video.categoryId`
  is YouTube's, as written),
  `Pattern` (the shared pattern language: meta regex + engine rewrite),
  `Phrases` (`phrasesToPattern` / `patternToPhrases`, nil = not phrases /
  `phrasePatternOnly`),
  `Filters` (a pattern is applied only when it reads back as phrases; the
  `topics` gate), `JSONValue` + `SyncMerge` (device files, merge; `WatchedEntry.seen`
  lives in the entry's `extra`, and anything but a whole number in range
  reads as nil; `refreshSeen` sets it on this device's entries for a full
  load's items, at most once a day each, `at` untouched; `pruneDeviceFile`
  drops own entries whose later of `at` and `seen` is 30 days old or more),
  `Progress` (what a watched entry means: `WatchedEntry.position` lives in
  the entry's `extra`; `isWatched` — marked, or a position in the last 10
  seconds of a video longer than that — `resumePosition`,
  `progressFraction` for the card's bar; `WatchedEntry.video`, the video of a
  playlist that was playing, and `playlistStart`, the video to start a
  playlist at and how far in: that one when the player's list still has it,
  else the first; `WatchedEntry.progress` and `playlistProgress`, how far
  through a playlist the player is by video count, which fills a playlist's
  bar; `markedEntry` keeps the position and the video on
  a mark and drops them on an unmark, `playedEntry` writes a position, and
  for a playlist its playing video, with
  `watched` true only at the player's reported end),
  `SyncStore` (Drive app-folder sync, debounced uploads, local pending copy
  uploaded again after a load finds Drive behind it or when the app leaves
  the foreground; never writes over its own Drive file if that couldn't be
  read; a load downloads its own file only when the listing's
  `modifiedTime` is not the one its last upload or download had; uploads run one after another, each chained to the one before and
  clearing `saving` itself — never wait for one in a `while let running =
  saving` loop that someone else must clear, which spins the actor for good
  (`SyncStoreTests`); every Drive call goes through `withDrive`, which
  renews a refused token once; a listing without this device's file wipes
  the profile only after `ownFileIsGone` confirms it — asked for by id, or
  listed again — and never when an upload ran while the listing was asked
  for; `watchedEntries`, `setWatched`, and `setProgress`, which keeps a
  position in memory at once, merging that one entry only, and starts an
  upload only when told to; the local file is written then, and otherwise
  within `positionWriteDelay`, 30 s, or by `persist()`, which
  `FeedModel.quitting` waits for when the Mac app quits;
  `noteLoaded`, which `FeedModel` calls with every full load's item ids —
  refresh, then prune, and an upload only when either changed something; a
  load some channels failed in still counts, a channel fetched by itself
  does not; the channels are the account's YouTube subscriptions and no
  others, each with its saved filter — `channelsFor`), `Drive`, `YouTube`
  (`GoogleAPIError.dailyLimit`: a 403 whose body has `error.errors[].reason`
  `quotaExceeded` or `dailyLimitExceeded`, `isDailyLimit`, read only on
  YouTube answers; never retried, renews no token; the errors carry no text
  of their own, `Strings.message(for:signedOut:)` words them; an uploads list
  that is "not found" is an empty one; `shortIds` is empty for a Shorts list
  that is "not found" and nil when the list couldn't be read — a 5xx twice,
  or a failed request; `uploads` asks `videos.list` only for the videos not
  in `known`, which a load fills with `settledDetails` of the videos
  `FeedModel` holds: nil, so asked again, for one that is live, upcoming or
  without a length), `Shorts` (`withoutShortsList`: a video that can't be
  a Short is not one, a candidate stays unjudged; `classifyShorts` probes
  only when the list couldn't be read), `ShortsProbe`,
  `Settings` (`SyncedSettings`: `feedSort`, `channelSort`,
  `autoplay`, `timeChip`, `topicChips`, `groupChips`, and the channel list's own
  `channelTimeChip`, `channelTopicChips` and `channelGroupChips`, read out of the device files'
  `settings` map, which merges like the other maps; a missing or unknown
  value reads as the default and the entry is kept. `SyncStore.settings()` /
  `settingEntries()` / `setSetting(_:value:)`; a file without the section is
  written back without it), `TextOrder` (the one case-insensitive compare:
  each scalar lowercased alone, then scalar order; behind the Title sort,
  channel names and chip labels),
  `FeedOrder` (`sortFeed`: the feed's orders — newest, shortest, title,
  their reverses `oldest`, `longest` and `titleReversed`, which turn only
  the first key round (`FeedSort.forward` names the order one reverses), and
  random — each ending newest first, then by id; Random sorts by
  `shuffleKey`, an FNV-1a hash of a seed and the id; `feedSortChips`, the
  menu's sort chips, an order and its reverse on each, and `sortChipPress`,
  what a press of one does: an unselected chip is chosen as it shows, the
  selected one turns round, Random reshuffles),
  `ChannelOrder` (off channels last in every sort. Newest: on with something
  fetched by newest fetched item, then on with nothing fetched; filters and
  watched marks don't count. Name. Unwatched: by the count given in
  `ChannelOrderEntry.unwatched`. Newest unwatched, a `ChannelListOrder`
  that is not a `ChannelSort` and so never a value of the synced
  `channelSort` setting: on with something unwatched by
  `ChannelOrderEntry.newestUnwatched`, then the rest as in Newest; it is the
  Mac sidebar's only order (`FeedModel.listOrder`, fed from the same items
  as `unwatchedByChannel`, so a row with a count is always in the first
  block), filters and watched marks count for it, and only the held order
  keeps an edit or a mark from moving a row;
  `HeldChannelOrder`: the rows a list shows — `recompute` takes the order
  as it is now, less the channels its chips drop (`kept`), `hold` keeps
  every row in place whether or not it is still kept, drops channels that
  are gone and puts newly kept ones last),
  `LoadProgress` (`loadFraction`: a full load's bar, `loadProgressStart`
  while the subscription list is read, then one equal step per channel
  fetched, failed or skipped; `FeedLoadSink.progress` reports the counts),
  `Logo` (the logo as `../design/icons/make.py` draws it, in the drawing's
  own coordinates: the yellow outline, the two bubbles, the play triangle
  and `Logo.beside`, the framing beside the name, and `Logo.alone`, all of
  it centered as in `sub-play-centred.svg`; `logoFrame`, the logo so
  many seconds into a load — make.py's `motion()`, a step every half
  second, and its `bubbles()`: the two resting bubbles float off, puffs of
  three follow every two seconds, and once the load has ended two last
  bubbles rise into the resting places — and `logoSettles`, when it is the
  still logo again; `LogoTests` holds make.py's numbers),
  `Chips` (the fifteen topics, `categoryNames` by YouTube category id;
  `topicLabel` is nil for any other id, which gets no chip and matches
  nothing; the topic chips' order, `chipRow`; the filter editor's,
  `editorTopics`; what the time and topic chips keep, `chipFiltered`;
  the channel list's row (shared/fixtures/channel-chips.json): `listedItems`,
  every fetched item of an on channel, of the kind it shows, that passes its
  filter, watched or not — what that row's topic chips are counted over —
  and `chipKeptChannels`, the channels with one of those inside the span and
  in a selected topic, nil when neither is chosen;
  setup's starting point, `startMarks`, kept per account in UserDefaults as
  a `PendingStart` (shared/fixtures/setup-start.json) — the choice, when setup finished and the channels that
  were on — by `keepPendingStart` / `pendingStart`; `applyPendingStart`
  marks a waiting channel's older items the first time a load fetches it and
  takes it off the list, so a channel that failed keeps waiting),
  `Groups` (shared/fixtures/groups.json: `groupName`, a typed name trimmed
  of the listed white space, 1 to 24 code points, nil for a longer one, which
  the name field keeps as typed with "Save" off; `filterGroups`, a saved
  filter's `groups`, which `ChannelFilter.groups` mirrors and writes only
  when changed; `groupNames`, the groups that exist, in chip order;
  `chipTitle`, what a row's title shows while chips are selected;
  `groupKeptChannels` / `groupFiltered` / `keptByBoth`, the group chips'
  filter; the edits `setMembers`, `renameGroup`, `deleteGroup` and the
  editor's `saveGroup`, each a `GroupEdit` of whole filters and the two
  selections, which `SyncStore.applyGroupEdit` saves as one edit with one
  time; `groupEdited`, the listed channels an edit changes, which
  `keepingEdits` puts over a running load's older copy;
  `SyncStore.savedFilters` is every saved filter, listed or not; names are
  compared by code point everywhere, in the app too, never with `==`),
  `WatchedMode` (the watched chip: `visitStart`, the mode a visit starts in,
  `modeFiltered`, `autoplayAdvances`, `emptiedBySelection`; the apps offer
  only unwatched and watched, `all` stays for the shared fixtures), `Autoplay`
  (`nextUnwatched`: what plays after an item ends; and the player's rules,
  shared/fixtures/player.json: `PlayerPlace` — large, card, minimized —
  `PlayQueue`, the page's list and watched chip as they were when an item
  was started, `nextInQueue`, `endOutcome` — with nothing next a card's
  player closes, the large and the minimized one stay on the ended item —
  `minimizedPlayerSize`, `largePlayerSize`),
  `Playback` (one item in
  one player, no web view: from the player's reports it says what to save —
  a video's position, and for a playlist the video playing with no length,
  every 5 s on the device, for Drive on pause and on
  `save(upload:)`, `watched` at the reported end; nothing for
  a live broadcast, which is marked when it ends, as a playlist is when its
  last video does; `failed`: a video the player reports an error for is
  over, unmarked; YouTube's player stops at such a video in a playlist, so
  the playlist is sent on with `.nextVideo`, once per video, and is over,
  unmarked, at the last one or when the player hasn't said within
  `placeWait`, 5 s, which video it is at; a skipped video is never saved as
  the playlist's place; a playlist whose first video can't play reports that
  before any state, names none of its videos and then takes no other of
  them, so `.remake` has the page make the player again with the `index`
  parameter (counted from 1) one further, until a video can play; its place
  is then looked up as usual; after `itemCount` videos, or `maxBadStarts`,
  25, that can't play, the playlist is over, unmarked; that is also how one
  that can't be loaded ends; when `.load` has reported nothing for
  `silentWait`, 10 s, the player is made again at that same video, once:
  only a reported error skips a video, so a slow one is never skipped;
  about one player in a hundred comes without the playlist's videos and
  reports nothing at all, and is made again in the same way,
  `maxBlankStarts`, 3, times at most), `FeedLoader`
  (`needsShorts`: uploads with Shorts on Hide or Only; `fetchChannelItems`
  asks for the `UUSH` list only then, and `ChannelItems.shorts` records
  whether it was read; `completeItems` returns what is there when it
  `covers` the filter, asks for the Shorts list alone — `addShortsMarks`,
  one request, none without a candidate — when only that lacks, and fetches
  everything otherwise; `fetchChannels` stops asking once the daily limit
  refuses a request and counts the rest as failed; `Prefetch`: the items of
  the channels `fetchOnly` names, 6 at a time, before the feed opens — a
  later `fetchOnly` keeps what is fetched or being fetched for channels
  still named, adds the Shorts list when a filter has come to need it,
  queues the new ones and takes the others out of the queue; the load given
  it builds on `items(_:)`),
  `Auth` (PKCE against the iOS client, refresh token in the Keychain; the
  sign-in page always asks which account, `prompt=select_account`;
  `signOut(revoke:)` forgets the sign-in here and withdraws Google's grant
  only when asked; declining the permissions is `AuthError.declined`, shown
  as nothing; a Keychain that won't keep the token fails the sign-in;
  `exchange` only returns the new tokens, a `NewSignIn`, and `keep(_:for:)`
  puts them in place of the old ones; everything that belongs to an account
  takes `tokens(for:)`, never `GoogleAuth` itself, so once another account
  is signed in it gets `signInRequired` instead of that account's tokens; a
  renewal overtaken by a new sign-in changes nothing),
  `SignIn` (`identifyAccount` asks Drive whose new tokens are and whether
  setup was finished, changing nothing on the device),
  `InfoPage` (a `shared/pages` file, Codable; `updatedDay`; `spans(of:)`
  splits a paragraph into plain runs and its `[label](url)` links, https:
  and mailto: only).
- `App/Shared/` — SwiftUI shared by both apps: `AppModel` (sign-in, first
  run, theme; the web authentication session is started by `SignInButton`;
  the account is the Google account as Drive's `about` reports it —
  `Account`: `id`, its `permissionId`; `name`, `photo`, `email` — kept as
  `subtube.account`, and needs no YouTube channel of its own; everything a
  device keeps per account is filed under that id; earlier versions filed it
  under the account's YouTube channel id: a start that finds such an account
  kept asks Drive who it is and refiles it (`keptAccount`,
  `moveAccountEntries`), or opens it where it was until Drive answers, and a
  sign-in, only while entries are still filed under a channel id
  (`oldAccountIds`), asks for the account's own channel once
  (`ownChannelId`) and refiles a match, going on whatever the answer;
  "setup done" is kept per account, `subtube.onboarded.<account id>`, and
  setup with no one signed in always opens on its first screen; an account
  without the mark gets setup unless the
  Drive app folder holds another device's file — this device's own, written
  by a setup not finished, doesn't count (`setUpElsewhere`); Sign Out
  uploads, forgets the account here and leaves Google's grant alone, so
  other devices stay signed in; Delete Profile empties the app folder and
  local state, then signs out and revokes the grant; a load that finds this
  device's uploaded file gone — `SyncError.profileDeleted` — wipes local
  state and restarts setup, unless a fresh listing shows another device set
  the account up again; a sign-in's tokens are kept only after
  `identifyAccount` worked, so one that fails — Drive not answering, a
  permission left off — leaves the account signed in before it, its feed
  and its tokens as they were; a switch uploads the leaving account's edits
  first, with its own tokens),
  `FeedModel` (the feed: `shown` is everything fetched that passes the
  filters, the watched chip — `watchedMode`, kept for the visit — and the
  time and topic chips, in the `feedSort` order, the random one under a seed
  that a full load and `reshuffle()` replace; `topicChips` are counted
  after the filters and the watched chip, `unwatchedByChannel` ignores the
  chips; a rebuild runs the filters over the items once, `feedPassing`, and
  the page, the counts and the channel lists' chips all come from that; a
  change of `channels` compiles only the filters that changed; `itemIndex`
  is the items by channel, built again only after they change, and
  `publishedTime` reads each date once until the next full load; an item that becomes watched or unwatched on screen stays until a
  full load, a filter edit, a change of the watched, time, topic or group
  chip, a group save or delete that changes the feed's selected groups, or
  a move between the feed and a channel's page, not a change of the sort; `watched` and `bars` are worked out from a
  mirror of the store's entries, `entries`, and each video's length;
  everything asked of the store about entries and settings goes through one
  queue, `storeCalls`, so saves land in the order made, and nothing in it
  waits for an upload: `flush()` and a position saved for Drive at once
  only start one there (`SyncStore.startFlush`); `recordProgress`
  saves the player's position, `resumeAt` is where a video opens and
  `playlistStart` where a playlist does;
  `player` is the one `PlayerSession`, and replacing it
  saves the old one's position: `open` starts a card, large on a Mac and in
  the card on a phone, keeping the page's list for what plays next;
  `minimize`, `minimizeCard` (a page change, and a rebuild that drops the
  card, call it), `enlarge`, `expandToCard` (only on the page the item was
  started on, while that lists it; `cardIsListed` says whether that page
  still does, whatever page shows), `closePlayer`; `playbackEnded` follows
  `nextInQueue` and `endOutcome`; `playStarts` and `cardScrolls` count
  cards started by hand and cards to scroll into view;
  `groups` are the groups that exist, `toggleGroupChip` /
  `toggleChannelGroupChip` select them, `feedTitle` / `channelListTitle`
  are the two rows' titles, `clearFeedChips` / `clearChannelChips` their
  "Clear", which writes only the settings that had something selected, `saveGroup` / `deleteGroup` the editor's two writes; the group
  chips wait for a full load (`fullLoadShown`); during a load the previous feed stays,
  greyed out, and filters edited meanwhile win over the load's copy; an
  edit to a shown channel that lacks something its filter needs —
  `isMissing`: its mode's items, or the Shorts list — fetches just that,
  after the load if one runs, six fetches at a time; the daily limit shows
  its text in place of the partial-load notice, or as the error, and drops
  the fetches still waiting; refreshing on an off channel's page refetches
  it; after setup each load, and each channel fetched by itself, marks what
  the channels still waiting for the starting point have from before it
  (`markBeforeStart`); a failed load shows `Strings.message(for:signedOut:)`
  — never an exception's own text — and the sign-in button only when
  signing in fixes it; a load that was called off shows nothing and fails no
  channel; `loadProgress` is the running full
  load's fraction, nil otherwise and for a channel fetched by itself;
  `orderedChannels` is the held rows, those the channel list's chips keep:
  `reorderChannels()` works them out again — a full load and a change of
  the channel sort, time, topic or group chips call it, a list calls it when it
  appears and when its search changes — and between those an edit, a count
  or a single channel's fetch moves no row and takes none away, and a
  channel that comes to be kept goes last; on a Mac the list has no chips,
  so `listKept` and `listOrder` make it every channel, newest unwatched
  first,
  whatever the saved channel sort and channel chips are, and the Mac writes
  neither; `channelTopicChips` is that
  row's topics; `explainsNoChannels` is true once a full load is shown
  and a span, a topic or a group is chosen: a list then empty, by the chips alone or
  with its search, shows "No channels for the selected filter."), `Player` (`PlayerSession`: one video
  or one real playlist, its `place`, the page it was `startedOn` and its
  `queue`; it owns its WKWebView — IFrame API, element full screen
  and inline playback on; the page's base URL and the player's `origin` and
  `widget_referrer` are `PlayerPage.identity`, `https://<bundle id>` read
  from the bundle, as YouTube asks of a native app —
  so a view showing it can go and come back without restarting it; the page
  posts the player's state and, each second while playing, its position,
  with the playing video's id for a playlist; a video is loaded with
  `loadVideoById`, since `loadPlaylist` with one id reports no error when it
  can't play; a playlist is only cued, and
  once ready the page posts its videos (`playlistReady`) and the session
  answers as `Playback.ready` says: `playVideoAt`, since `loadPlaylist`
  hangs with no error when the video it starts at can't play, and
  `loadPlaylist` only to start partway into a video or when the player has
  no list;
  every 250 ms it has `Playback` check its waits, and
  checks whether the web view is in no window, in a hidden or minimized
  window, or under a sheet or anything else presented, and pauses the video through the page's `cover()`, which plays it again once
  clear; a `cover()` that comes before YouTube's player is ready is kept
  and pauses the video as it starts, and one the page had no script for yet
  is asked again; a card's player in no window for a second is minimized;
  for half a second after it starts in a card, and after YouTube's full
  screen ends, a card under half showing keeps the player (`isSettling`)
  while its list scrolls it into view; `PlayerNavigation` opens a link
  pressed in YouTube's player in the browser, and loads the page again
  where the video was when the web view's process dies; the page's
  `onError` report goes to `Playback.failed`;
  the checks end with the session, and `webView` is nil once it is closed;
  `isFullScreen`: the web view is in a view that is not a `PlayerHolder`,
  so YouTube's full screen has it — until it is back there is no covered
  check, a card going out of view doesn't minimize (the session does that
  afterwards if the card still doesn't show), and a holder asking for the
  web view waits;
  `showsFrame` is set while the last tap or hover was on the video, and
  `isFramed` is that outside a card — a card's player never has a frame
  and looks like the card with the video in it: on iOS
  a `TouchWatcher` on the window sees every touch begin and takes none
  (a touch anywhere else, so also the start of a scroll, hides the frame),
  on a Mac the overlay tracks the pointer and a `ScrollWatcher` hides the
  frame on any scroll; the frame fades in and out over 0.15 s, not under
  reduced motion; its buttons are 44 pt targets on iOS, reaching up out of
  the bar, and "Expand" or "Minimize" and "Close" are also accessibility
  actions of the player, there without a hover or a tap;
  `YouTubePlayerView` fills the box it is given and draws `PlayerFrame` —
  a 37 pt bar with the title, "Expand" (minimized) or "Minimize" (Mac's
  large player), and "Close", and a
  hairline — as its background, larger than the box, so nothing is ever
  over the video and it neither moves nor resizes;
  `minimizedPlayerRoom`: while the player is minimized, a bottom inset as
  high as it and its margins after a list's last row — the feed, a
  channel's page, the Channels list and Settings on iOS, the feed grid on
  a Mac), `GroupEditor` (a
  draft, saved only by "Save", which needs a name and one channel on; on
  iOS a sheet with "Cancel" and "Save" in its bar, the name, "Search
  channels", the rows, and "Delete Group" under them; on macOS it fills
  the details panel with one bottom row, "Delete Group" leading and
  Cancel / Save trailing; only the rows scroll, in one card as high as they
  are; it sits on the panel's page background at `panelInset`, 16 pt, as the
  filters do, and its name field is a `fieldBox`;
  `ChipTitleButtons`, the
  pencil "Edit group" and the × "Clear"), `ChipViews` (`Chip`, a
  toggle or a removable phrase, which VoiceOver names "Remove {phrase}";
  `CycleChip`, as wide as its widest label, which
  VoiceOver names by what it sets and its choice: "Sort: Latest",
  "Time: All time", "Show: Unwatched"; `RoundChip`, as tall as the others
  and holding only a symbol: `NewGroupChip`, a +, and `FeedMenuButton`,
  `slider.horizontal.3`, named "Sort and Filter", which opens the feed's
  menu in a popover under it — a popover on an iPhone too — and is drawn
  selected while the time chip is not on "All time" or the watched chip is
  on "Watched"; the menu, `FeedMenu`, is two rows of chips with a divider
  between, no wider than the row it opens from and wrapping when it would
  be: "Auto-play", a toggle; the time chip, selected on anything but "All
  time"; the watched chip, "Unwatched" or "Watched", selected on "Watched";
  then one chip per entry of `feedSortChips`, the one holding the feed's
  order selected and each other one showing the order it last had; the
  menu's chips and its button change over 0.15 s, not under reduced motion;
  `ChipRow`, which fades out
  over 40 pt at an edge with chips beyond it and shows no scroll indicator:
  its leading chips, a divider, `NewGroupChip` and
  the group toggles, a divider, then the topic toggles; there is no clear chip;
  `FeedChipRow` — the menu's button, which stays put, then a `ChipRow`
  without leading chips; no group chips on a channel's page — and `ChannelChipRow`
  (sort, time, groups, topics; iOS only) are the two rows; `NoChannelsForFilter`; `FlowLayout`), `FeedViews` (also `LoadProgressBar`: 3 pt
  of Sunflower over the top edge of the feed while `loadProgress` is set,
  running to the end and fading out when the load finishes; no animation
  under reduced motion; to accessibility a progress value), `FilterForm` (`PhraseFields`: the pattern as phrase chips
  over `PhraseInput`, an AppKit/UIKit field because SwiftUI's reports
  neither Return nor Delete-when-empty on a phone; "Case" is a segmented
  group, "Ignore" or "Match", for `caseSensitive`;
  Topics lists all fifteen as toggles for the filter's `topics`, hidden for
  playlists; its segmented groups are `SegmentedRow`: on macOS
  a label with `BrandSegments` at natural width on the right, under the label
  when they don't fit, on iOS the system's picker. The fields are in one
  order on both: "Show in Feed"; Show, Shorts, Live, Hide Videos Under; the
  phrases; Topics. On iOS the form is a grouped `Form`. On macOS it is cards (`panelCard`) on the panel's page
  background, no lines between rows: "Show in Feed" in a card alone, then
  `PanelSection`s, each a title over a card of `PanelRows` — "Videos" (Show, Shorts, Live, Hide Videos Under; only Show
  for playlists), the phrases (their chips inside the field's box, before
  what is typed: `FlowLayout`'s `trailingFill` gives the field the rest of
  its row), and "Topics" with its line of explanation),
  `NuxView` (the first run uses the app's own controls; its screens are
  intro, sign-in, "Choose channels", "Shorts", "Where to start", done; Back
  is on every screen but the first and the last, and from "Choose channels"
  it goes to the sign-in screen, where signing in again moves on.
  `GoogleSignInButton` is Google's own button on both platforms: the
  four-colour mark (`GoogleG` in the asset catalog, Google's paths, never
  recoloured), "Sign in with Google" in exactly that capitalisation, as the
  heading over it too, on white with a #747775 stroke in light and #131314
  with #8E918F in dark; it is never Sunflower.
  On Mac it sits centred under the sign-in screen's text with the agreement
  line below it, and the bottom row there holds only the dots and Back.
  `SignInAgreement`, the line "By signing in, you agree to SubTube's Terms
  and Privacy Policy." with its two links, sits directly under every
  `GoogleSignInButton`: setup's and the Mac Settings window's when signed
  out; its links show their page in an `InfoPageSheet`.
  "Choose channels" shows only skeleton rows while it loads, its rows by
  name (`channelsByName`), and under a failed load "Refresh", or the sign-in
  when only that helps.
  "Choose channels" loads channels only; its Next saves the switches and
  calls `FeedModel.prefetchEnabled()`, which fetches only the channels left
  on, so one turned off costs no quota; "Shorts"' Next saves the choice and
  calls it again, so a Hide or Only choice adds the Shorts lists; the first
  full load takes the prefetch when the feed opens; the starting point is
  kept on the device, with the channels that were on, until each has been
  fetched; the decisions are in `Setup.swift`),
  `InfoPageView` (`InfoPageKind`, the three bundled pages, loaded once; the
  page: its title as the heading, "Open on the Web" to its address,
  "Last updated" and the day as a long date, the intro, then each section's
  heading over its items as bullets; selectable, links in `Color.gold`;
  `InfoPageSheet`, the page with "Done": in a `NavigationStack` on iOS),
  `SettingsViews` (also `Links`, the addresses the apps link to;
  `LegalLinks`, "Privacy Policy", "Terms", "Support", "Feedback",
  "Source Code" and "Other Devices" side by side in Settings, in two rows
  where one doesn't fit, three where two don't:
  the first three show their page — pushed on iOS's Settings
  stack, a sheet from the Mac Settings window's Account pane — and Feedback,
  Source Code and Other Devices open the GitHub issue list, the repository
  and https://subtube.hafa.cc/devices in the browser; that page also offers
  the Android app, which these apps must never mention (App Store rule
  2.3.10);
  `YouTubeAttribution`, "Videos from YouTube" as a small muted link to
  youtube.com, text only: after the last card or the empty text of the feed
  and of a channel's page, not while `FeedModel.showsSkeletons`, and at the
  end of the channel list;
  on a Mac `ItemCard` has 12 pt corners, the channel's avatar (28 pt, not on
  a channel's own page) left of a two-line title, and "Channel · date" under
  the title; on every platform a watched card is dimmed — thumbnail at half
  opacity, title lighter and secondary — the card of the item the
  player has too, and not while the watched filter shows only watched items;
  under the pointer
  the card lies on a rounded plate and a 44 pt Sunflower disk with an ink
  triangle is on its thumbnail, both fading over 0.15 s, not under reduced
  motion; the grid's cards are at least 300 pt wide (`feedGridColumns`);
  `ItemCard`'s progress bar is also the control that marks an item watched
  or unwatched (`FeedModel.toggleWatched`; the card stays where it is until
  the list is next built; none on the card of the item the player has, in
  any place — card, minimized or large — since the player's own saves
  would undo the mark): a clear button
  over the bar, never over the player — on a Mac an 18 pt strip inside the
  thumbnail's bottom edge, which shows a grey track and a 7 pt bar under
  the pointer, on iOS a 44 pt target centred on the bar, half over the
  thumbnail and half over the text, with no track, only the fill; the
  fill animates unless motion is reduced; on iOS `watchedSwipe()` also puts
  the toggle on the card's list row as the system's swipe actions, the same
  grey button on both edges with an icon over "Mark watched" or "Mark
  unwatched": a full swipe toggles and the row slides back, a short one
  leaves the button showing to be tapped; how far a full swipe is, its
  haptic, the edge swipe back and VoiceOver's row action are the system's;
  also on the card of the item the player has, in any place, where it
  closes the player first, saving its position, so that save can't undo
  the mark; not during a load), `Brand` (also `MovingLogo`, the logo drawn in a `Canvas` from
  SubtubeCore's `Logo` in a framing's 24 by 24 box, `LogoMark`, that
  logo beside the name, with no image of it in the asset catalog, and sized
  by its body so only the fin and the body take layout room, and `Wordmark`,
  the logo beside the name (the app's, or the feed's title) with the body
  four fifths of the name's line;
  while `loading` — setup's first screen passes `FeedModel.loading` — the
  logo plays `logoFrame`, a load that begins while the ending plays waits
  for it and then starts from the triangle, and under reduced motion the
  logo stays the still play logo; the one shimmer, `shimmering()`, and
  `skeleton()` for stand-ins: a first load shows skeleton cards, a reload
  sweeps the greyed feed with a dark band on light and a light band on dark;
  still under reduced motion; the card that holds the player is never
  greyed, swept or disabled), `RemoteImage` (the picture behind `Avatar` and
  `Thumbnail`: decoded pictures are kept in one `NSCache`, looked up before
  the placeholder is drawn, so a row scrolled back shows its picture at
  once, and one address is fetched by one request however many views ask),
  `channelsMatching` (the one "Search
  channels" filter, ignoring case and nothing else: the Channels tab, the
  group editor and setup), `channelsByName` (the one by-name order, the
  shared compare), `offChannelOpacity` (0.45, on an off channel's picture and text in every
  list, never on the row's switch),
  `Strings`.
- `App/macOS/` — `NavigationSplitView` (sidebar: the Feed row with its
  unwatched count as a number, then under a plain "Channels" header with no
  chips always every channel, newest unwatched video first: 44 pt rows with a 26 pt
  avatar, the name and under it "3 unwatched", "Off" for a channel that is
  off, or nothing; the rows are drawn by `MacSidebar` in a scroll view, not
  by a `List`, so the selected row is Sunflower with ink text whatever the
  system's accent is, the row under the pointer gets a grey fill, and with
  the keyboard on the sidebar the up and down arrows move the selection;
  the YouTube attribution is the last thing in the scrolling list, right
  after the last channel row and never pinned to the bottom, gone with the
  sidebar when it is collapsed; `ChannelsButton` (`play.square.stack`) is the
  sidebar's own toolbar item in the removed system toggle's place, so it
  sits at the sidebar's trailing edge and moves to the page's toolbar when the
  sidebar is collapsed; on a channel's page `PageFiltersButton`
  (`line.3.horizontal.decrease`, "Filters", named "Filters for {channel}",
  gold while the panel shows the filters) is the toolbar's last item, at
  its trailing edge, and opens the details panel on that channel's
  filters, or closes the panel when it shows them; a click on a sidebar
  row selects it, or refreshes when it is already selected; the details panel's width (280 to 420, 320 to start)
  is set on the outermost view in the inspector, where it takes effect;
  every channel list but setup's uses `FeedModel.orderedChannels`; the
  sidebar is always on screen, so it asks for a new order when Feed or a
  channel is selected, when the player opens or closes and when the
  Settings window appears or goes; detail: the toolbar shows no title —
  the window keeps one for the Window menu — and `MacPageHeading`, the
  toolbar's leading item, as wide as the page leaves beside the Filters
  button so a long name is cut, takes its place: the name, `title2` bold ("Feed", the selected groups' and topics'
  names, or the channel's name; on the feed, not a channel's page, after
  the logo as `Wordmark` draws it, playing while a load runs), the borderless pencil and × after it while
  chips are selected (a channel's page gets only the ×), then the video count
  on the name's baseline in caption-sized secondary text (hidden during the
  first load but keeping its place); the page starts with the chip row, the menu's button first,
  with no line under it, then the grid, whose number of columns is worked
  out from its width so a change of it (the panel opening or closing, the
  window resized) moves the cards to their new places over 0.3 s, not
  under reduced motion and not for the grid's first count; the chips stay in place and only the
  grid scrolls, fading out over 16 pt at its top once scrolled
  (`ScrollTopFade`); all 20 pt in; the load bar lies over the page's top
  edge; a page with nothing to show has `MacEmptyState` centered in place of
  the grid: a 64 pt Sunflower disk with an ink check mark, the empty text as
  a heading, and "Refresh"; inspector: on the page's background
  (`Color.page`), not the inspector's material; filters, opened
  only from the toolbar's Filters button and never by selecting a channel,
  in `MacFiltersPanel`, headed "Filters" in the toolbar's row (drawn over
  the form, moved up by the panel's top safe-area inset into that row,
  which is otherwise empty over the panel, and left out while the toolbar
  is hidden; the form keeps 8 pt at its top, without which its scroll view
  draws nothing in a snapshot), with no channel name, since the page beside
  it names the channel; selecting another channel keeps the panel open on that one and
  selecting Feed closes it; the group editor takes the same panel: opening
  one replaces the other, a change of page drops the draft, and the editor
  gives the panel back as it was, closed if it was closed; no Refresh
  button in the toolbar: clicking the sidebar row already
  showing refreshes, as does Feed → Refresh, Cmd-R; `MacControls`: what
  the system would draw in its accent color, drawn in the app's —
  `BrandSegments`, the segmented control of every `SegmentedRow` and of
  Settings' theme choice: the selected segment Sunflower under ink, sliding
  over 0.15 s, not under reduced motion; with the system's keyboard
  navigation on it takes the focus, shown by a dark-gold outline, and the
  left and right arrows move the choice; to VoiceOver it is the system's
  segmented picker — `fieldBox`, a text field's outline, dark gold while it
  has the keyboard, around plain fields that draw no focus ring, and
  `Hairline`, `PanelSection` and `PanelRows` for the panel), `MacPlayerOverlay`
  draws the one player in both places with one view, so the web view never
  changes parent, and the change between the two animates over 0.2 s, not
  under reduced motion: large over the dimmed app (a button), where a click
  beside it or Escape minimizes, and minimized, 356 by 200 at the window's bottom
  trailing corner, sized by the whole window and only moved left of the
  details panel while that is open, with the
  app in use behind; the frame shows while the pointer is over the video
  or where its bar sits, drawn or not (the overlay's room for the bar is
  a hover shape) — a deliberate difference from the web app, which also shows
  it on pause, on a first click and on keyboard focus: the page here
  reports none of those to the overlay
  (the window's toolbar stays above it), `FeedCommands` (Feed menu),
  Settings scene (General, Account). The window losing the focus saves and
  uploads nothing; only the app going to the background does
  (`leftForeground`), and quitting writes the playing position to disk
  (`quitting`).
- `App/iOS/` — `LaunchSplash`: the launch screen (`Info-iOS.plist`'s
  `UILaunchScreen`: `LaunchLogo`, `sub-play-centred.svg` at 192 pt, which
  `make-icons.sh` writes, on `LaunchPage`, white or black as the feed) is followed by
  the same logo, a 192 pt `MovingLogo` in `Logo.alone` at the center of
  the whole screen, safe areas ignored as iOS ignores them, so it doesn't
  move; it plays, with `LoadProgressBar` on a track 38 pt under its box,
  laid over so the logo stays put; `RootView` shows it while the sign-in is
  looked for and, for an account past setup, until the first full load has
  ended (`FeedModel.fullLoadEnded`, worked or not), then fades it out once
  and for good: setup and later loads never show it. Tab bar (Feed, Channels under `play.square.stack` as the
  Mac's `ChannelsButton`, Settings; tapping Feed while the feed shows
  scrolls to the top and refreshes, and pull to refresh stays); the Feed and
  Channels tabs have the standard large title, alone, except that on iOS 26
  and later the Feed tab's is `Wordmark` with "Feed" in the
  `ToolbarItemPlacement.largeTitle` spot, which replaces the title's text
  (the inline title it shrinks to is still the navigation title) and
  plays while a load runs. The Channels list's
  first row is its chip row, then `ChannelSearchField`, which narrows what
  the chips keep. The chip row, the menu's button
  first, is the first row of the feed and of a channel's page; a channel's
  page has an inline title, the channel's name, with the Filters button
  beside it and, while it has topics selected, the × "Clear" before that;
  the load bar lies over the top edge of both lists, so under the
  Feed tab's large title until that collapses, then under the bar, and is
  not drawn while a card holds the player, which it could lie over. A channel's page is
  pushed from a feed card or the Channels list (unwatched count left of each
  switch), and its Filters
  button, the filter symbol `line.3.horizontal.decrease.circle`, opens the
  filter sheet over it; a card plays in place of its
  thumbnail, one at a time (never under 200 pt high, so on a narrow phone
  the playing card is a little taller than its thumbnail). When less than
  half of it shows (`onScrollVisibilityChange`), the page or tab changes,
  or the card leaves the list, the same web view moves to the overlay on
  the tab view (a card pressed while under half of it shows is first
  scrolled into view, no further than brings it in, and plays there):
  bottom trailing, 16 pt in and 16 pt above the tab bar (the
  Feed tab reports its bottom safe area for that); that move changes the
  web view's parent, so it is not animated. "Expand" restores the
  tab and stack the card was started on (`playerOrigin`), then
  `expandToCard`; a list that appears with the player in a card scrolls to
  it. When that page no longer lists the item, "Expand" does nothing and
  the player stays minimized — a deliberate difference from the web app,
  which plays it large, and from Android, which goes to the starting page:
  a phone has no large player. The app leaving the foreground saves and
  uploads inside a background task; the video is not paused by the app, as
  on the web and unlike Android. While a row's chips are selected its tab's title is
  inline, the names, with the pencil and × as trailing bar buttons.

## Shared behaviour

`../shared/` is the spec. `SubtubeCoreTests/SharedFixtureTests.swift` loads
every fixture from the test bundle and must pass. The build copies `fixtures`,
`pages` and `patterns` there through links beside the tests, because Xcode
Cloud runs the tests on a machine without the repo. Never change shared
behaviour here alone; change `shared/` first.

## Brand

`AccentColor` is Sunflower. Yellow fills always carry ink text, `Ink`
`#1B1E24`, a slightly blue charcoal (`ProminentButtonStyle`); text, links and icons on light use `Color.gold`
(dark gold, Sunflower in dark mode). iOS sets `.tint(.gold)` at the root;
switches set `.tint(.sunflower)` themselves. On a Mac the system's accent
color is the user's, not `AccentColor`, once they pick one in System
Settings: anything that must be Sunflower is drawn by the app (`MacControls`,
the sidebar's rows), never left to a system control's accent. Still the
system's: the Settings window's selected tab, the text selection and
insertion point, alerts' default buttons, menus, and the keyboard focus ring
of ordinary buttons. Icons: `Config/make-icons.sh`
from `../design/icons/sub-play-centred.svg` (all of the logo centred on the
tile) and the launch screen's `LaunchLogo`, the two 16 pt files from `sub-play-centred-small.svg`, which has one
large bubble; the logo beside the name is drawn by `LogoMark`, fin and body
centred.

## Copy

All user-facing text is in `App/Shared/Strings.swift`, error messages
included: SubtubeCore's errors carry none. The one exception is the fifteen
topic labels, `categoryNames` in SubtubeCore, which the shared fixtures
check and the chip order sorts by. New wording waiting for
approval is marked `COPY-DRAFT`. The same thing is worded the same on every
platform (web, Android); only capitalization follows the platform, except
"Sign in with Google", which is Google's wording everywhere.

Capitalization by kind of control: buttons and links you can see, and row
and section labels in a form, are title case on both platforms; headings of
a screen, sheet or panel, and the tooltips and VoiceOver names of icon
buttons, are title case on a Mac and sentence case on an iPhone; chips,
placeholders, body text, messages, summaries and a dialog's question are
sentence case on both.

The iOS channel rows' one-line summary is `filterSummary` (`FeedViews`):
`filterSummaryParts` in SubtubeCore decides the parts, in the editor's order
with the topics last ("Only Music, Gaming", names by name ignoring case),
and `Strings.summary` words each.

## Run and look

- `xcodebuild -project SubTube.xcodeproj -scheme SubTube -destination 'platform=macOS' -allowProvisioningUpdates build`
- `xcodebuild -project SubTube.xcodeproj -scheme SubTube -destination 'generic/platform=iOS Simulator' build CODE_SIGN_IDENTITY=-`
- The Mac app keeps the refresh token in the data protection keychain
  (`kSecUseDataProtectionKeychain`, as on iOS), so rebuilding doesn't sign
  it out; that needs the `keychain-access-groups` entitlement, which only
  the team's development certificate can sign. A machine without it, or a
  copy to take pictures of, builds with `CODE_SIGN_IDENTITY=-
  CODE_SIGN_ENTITLEMENTS=` and its own `-derivedDataPath`: that copy runs
  `-demo` but can't keep a sign-in. Never build ad hoc into Xcode's own
  DerivedData: it replaces the signed copy.
- Debug builds take launch arguments to show screens without a Google
  sign-in: `-demo` (mockup data, no network), plus `-select:<channelId>`
  (on macOS with `-filters` the details panel opens on that channel's
  filters), `-play` (with `-video:<videoId>` the card plays that real video, which
  needs the network but no sign-in; use it to check the player after any
  change to `PlayerPage`), `-signedOut`, `-nux`, `-nuxStep:<0-5>`; iOS also
  `-tab:channels|settings`, `-channel:<channelId>` (with `-tab:channels`,
  opens that channel's page), `-filter:<channelId>` (the page, then its filter
  sheet), `-channelTime:<none|day|week|month>` and `-channelTopics:<id,id>` (the
  Channels list's time and topic chips), `-topics:<id,id>`
  (the feed's), `-groups` (the demo channels in three groups),
  `-groupChips:<name,name>` and `-channelGroupChips:<name,name>`,
  `-newGroup`, `-editGroup:<name>`, `-toggleWatched:<index>` (presses the
  bar of that card of the feed), macOS `-barHover` (every card's bar as
  under the pointer) and `-cardHover:<index>` (that card of the page as
  under the pointer); with `-play`: `-minimized`,
  `-playerFrame`, `-minimizeAfter:<seconds>`, iOS `-expandAfter:<seconds>`,
  and `-mute`, which mutes the player as soon as it is ready — always pass
  it with `-video:`, `-bottom` (the filter sheet, the feed, the Channels list and Settings
  start scrolled to the end); macOS also `-sidebarCollapsed`; both platforms
  take `-theme:<light|dark>` (not saved), iOS `-splash` (`LaunchSplash`
  stays; with `-loading` its bar shows) and `-loading` (the feed as
  during a reload, its bar stopped at three channels of eight; with `-empty`,
  as during the first load), `-watched` (the
  watched chip on Watched), `-filterMenu` (the feed's menu opens five
  seconds after launch: a Mac's closes when the app stops being the active
  one, so it opens late, shortly before a snapshot is taken) and `-confirmDelete` (the Delete
  Profile confirmation, once Settings shows); macOS `-settings` opens the
  Settings window, on the pane `-settingsPane:<general|account>` names, and
  `-infoPage:<privacy|terms|support>` shows that page over the Account pane. Values ride in the same
  argument: macOS opens any bare argument as a file and then skips the main
  window.
- macOS screenshots without screen-recording permission:
  `open -W -n …/SubTube.app --args -demo -snapshot:<name>` writes PNGs to
  `~/Library/Containers/cc.hafa.subtube/Data/tmp/snapshots/<name>`, each
  window twice half a second apart (`later-…`) to show what moves. The web view doesn't render in them, and in the sidebar and the details
  panel secondary text comes out black and secondary symbols white (the
  panel's × is missing on light); an open popover is
  a window of its own, so a picture of its own, with noise where its shadow
  is, and `windows.txt` has each window's frame for putting the two together; a dark window's
  details panel comes out with its text, cards and switches in the wrong colors.
- iOS: `xcrun simctl io <device> screenshot`. Use an existing simulator; never
  create one.

## Release

macOS and iOS are cut separately; each has its own version line in
`Config/Versions.xcconfig`.

1. Run the `ios-cut` or `macos-cut` GitHub workflow with a patch, minor or
   major bump. It waits for the `xcode-cloud` and shared jobs of `build.yml`,
   rewrites that platform's line, commits `ios v<version>` /
   `macos v<version>` to main and pushes the tag `ios-v<version>` /
   `macos-v<version>`.
2. Xcode Cloud has one workflow per platform, started by tags beginning
   `ios-v` / `macos-v`. Each has an Archive action with platform iOS or
   macOS and scheme `SubTube` (Release), and supplies the build number.
3. The archive goes to TestFlight; App Store submission is done from App
   Store Connect.

The tests run in Xcode Cloud too, in a workflow named `tests`: a Test action
with scheme `SubTube` and platform macOS, and a Build action for iOS, because
nothing else builds the iOS app before a release. `build.yml`'s `xcode-cloud`
job finds both results by the names of the workflow and its actions, on the
exact commit, and fails if either never ran. It starts on every pull request
change and every change to main, with no file filter, because a release looks
up the result of main's tip whatever that commit touched; a Manual Start
condition lets it be started by hand too. Auto-cancel is off for main, so
that each of its commits gets a result.

## Gotchas

- `GoogleClient.iOSClientID`: one Google iOS OAuth client (bundle id
  `cc.hafa.subtube`) serves both apps, in the same Cloud project as the
  other platforms' clients or the Drive app folder isn't shared.
- Drive filters carry no channel id/title/thumbnail; those come from the
  subscription list.
- A pattern read from Drive that isn't phrases (or fails the meta regex) is
  treated as no pattern, and written as empty the next time its filter is
  saved; the editor only ever builds patterns from phrases.
- The YouTube embed refuses a page that sends no referrer (error 153), so
  the player page must keep a base URL. `https://cc.hafa.subtube` played a
  public video on the iPhone 17 simulator (iOS 27) on 2026-10-04.
- `ToolbarItemPlacement.largeTitle` (iOS 26) made the Channels tab's bar
  drop its large title and show nothing in its place, so no control sits
  beside a large title; what goes there must carry the title's text itself,
  as the Feed tab's logo does.
- A list row scrolled off screen is torn down, so the playing web view
  belongs to its `PlayerSession`, not to the row. Moved from the card's
  holder to the overlay's and back in one update, it kept playing on the
  iPhone 17 simulator (2026-10-05).
- Nothing may be drawn over the player, not even an invisible view: the
  frame is a background, taps are watched from the window, and hover from
  a region that only reads the pointer.
- `~/Library/Containers/cc.hafa.subtube` can be unreadable from a terminal.
  A copy built with `CODE_SIGN_ENTITLEMENTS=` and its own
  `-derivedDataPath` is not sandboxed and writes `-snapshot:` to
  `$(getconf DARWIN_USER_TEMP_DIR)snapshots/<name>`.
