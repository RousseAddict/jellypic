# 09 — Settings and maintenance

Scope: livrable 1, step L1.5. The settings card is the only place in the app that
is not photos, so it carries everything that has nowhere else to live: appearance,
cache, resync, sign out.

## 1. A card, not a screen

Settings is a child view controller presented over the grid, not a pushed
`UINavigationController` screen. There is no navigation bar anywhere in the app;
adding one for four rows would have been the first piece of system chrome in the
design system.

It is a `CardSheetViewController` — the dimming, the slide-up, the gestures, the
close button, the portrait/landscape sizing **and the header/scroll/footer
skeleton** all live in the base class, shared with the viewer's details card.
Rationale in `docs/05` §4.1. This file supplies a header view and three groups;
it activates no constraints of its own.

The card grows to its content and stays anchored to the bottom in portrait; in
landscape it becomes a full sheet.

The identity header goes in via `setHeaderView`, which puts it **outside** the
scroll view, on the same row as the X. It has to be outside: the close button is
fixed to the card, so anything that scrolls would pass under it. A fixed header
means the only thing that ever travels beneath the X is empty padding, and it
also gives the scrolling region the whole of the landscape sheet below a two-line
header.

## 1.1 Identity header, then titled sections

Ratified in chat over a flat list and over a version with no section titles.

The top of the card is not a "Settings" title — it is the library name in the
title font, with the server URL and the indexed count under it in secondary text.
The card is opened from one button on one screen; a label saying "Settings" spends
the most prominent line in the card restating what the user just tapped. The
useful headline is *which library, which server, how much of it is here*.

Below that, three groups, each with a micro-header in uppercase semibold 12 with
0.9 pt of kerning: **Appearance**, **Storage**, **Account**. The uppercase header
is the convention every iOS user has read a thousand times, and it survives the
settings growing — an unlabelled group stops being self-evident at the fourth one.

`SettingsGroupView` is the squircle; the rows inside it are transparent. That is
the inversion from the first version, where each row carried its own background
and the card read as a stack of loose buttons. A group draws one `field`-coloured
squircle and inserts a hairline between consecutive rows, inset 16 pt on the
leading edge to line up with the row titles. The hairline is `1 / UIScreen.main.scale`
tall — a 1 pt line is two device pixels on the 5s and reads as a border.

`SettingsRowView` is a `UIControl`: a title on the left, a right-aligned detail
label with `.defaultLow` horizontal compression resistance so a long value shrinks
instead of pushing the title out, and 50 pt of intrinsic height. `isDestructive`
paints the title in `palette.danger`; `isHighlighted` and `isEnabled` both drive
`alpha`, which is all the feedback a transparent row needs.

Both live in `SettingsViewController.swift` rather than their own files — the
project file is hand-written, and two more entries for two small controls is six
pbxproj edits each.

**Sign out is a row, not a button** (ratified). It was a full-width accent
`ActionButton`, which made the rarest and most destructive action the most
attractive thing on the card. As a red row in the Account group it is findable and
unambiguous without being an invitation. The cost is the loading state: there is no
`isLoading` on a row, so the logout request shows as `detail = "Signing out…"` with
the row disabled.

**The card scrolls internally when it would otherwise reach the top of the
screen.** That rule now lives in the base class (`docs/05` §4.1) rather than here:
the scroll view's height matches its content at priority 999, and the card's
`top >= safeArea.top + 64` is what eventually breaks it.

It used to be a local `heightAnchor <= view.height * 0.92`. The multiplier was
0.85 first, and that was wrong on the 5s: the three sections came to roughly
461 pt against 451 pt of visible card, so the Account group was clipped with about
10 pt of scroll range — technically scrollable, indistinguishable from broken. A
card that overflows by a hair is the worst case, because there is no visible cue
that anything is below and no room for the bounce that would reveal it. The
answer was both a looser cap and a compaction (section spacing 22 → 18, the gap
under the identity header 26 → 22, the top inset 26 → 24, row height 50 → 48).
The compaction is what survived: the card fits outright at the 5s floor, and
scrolling is the safety net for landscape and large Dynamic Type rather than the
everyday mechanism. The 64 pt strip that replaced the multiplier says what it is
protecting — somewhere to tap to dismiss — where `0.92` did not.

`alwaysBounceVertical = false`, so a card that fits does not rubber-band and does
not fight the swipe-down dismissal. The scroll indicator stays on inside the card
— unlike the grid, there is no second indicator here to collide with, and it is
the only signal that content continues below the fold.

## 2. Appearance

A `UISegmentedControl`, because there are two or three mutually exclusive values
and the result is visible instantly behind the card — a picker or a push screen
would hide the thing being previewed.

The segments are built at runtime:

```swift
var modes: [ThemeMode] = [.light, .dark]
var titles = ["Light", "Dark"]

// LEGACY(ios12): userInterfaceStyle does not exist, so "System" could only ever answer light.
if #available(iOS 13.0, *) {
    modes.insert(.system, at: 0)
    titles.insert("System", at: 0)
}
```

Ratified in chat after the user asked for exactly this: *"je voudrai l'option 2,
mais l'option 1 sur ios 12 c'est possible ? Genre on cache le systeme pour ios 12"*.

The reason "System" cannot ship on the 5s is `UITraitCollection.userInterfaceStyle`,
which is iOS 13+. On iOS 12 there is no OS-level appearance to follow, so a
"System" segment would silently mean "Light" — an option that lies. Hiding it is
better than disabling it: a greyed segment invites the user to wonder what is
wrong with their phone.

`themeModes` is kept as a parallel array so the selected index maps back to a mode
without hardcoding offsets that differ per OS version. If the stored mode is not in
the list, selection falls back to `Theme.isDark ? .dark : .light` — the resolved
appearance rather than an arbitrary segment.

**System UI follows the app's choice, not the OS's** (ratified 2026-10-15). On
iOS 13+ the palette only reached views jellypic draws; alerts, the keyboard and
the segmented control kept the OS appearance, so *Light* on a dark phone gave
black alerts in a white app. `RootViewController` now sets the window's
`overrideUserInterfaceStyle` from the mode (`.unspecified` for *System*). Three
smaller holes closed with it: under *System*, a live OS switch now re-themes the
app (`traitCollectionDidChange` posts `Theme.didChangeNotification`) instead of
waiting for a relaunch; the status bar is refreshed on every theme change; and
the light palette asks for `.darkContent` — `.default` means "follow the OS" on
iOS 13+, which is white text over a light grid when the OS is dark. The grid's
refresh spinner takes `textSecondary`.

## 3. Image cache

`ImageLoader.clearCaches()` empties both the `URLCache` on disk and the `NSCache`
of decoded bitmaps. It does **not** touch credentials or the Core Data index —
the grid stays populated and the app stays signed in. Only pixels go.

The row is labelled by what it holds, not by what tapping it does: its detail
shows the current size, and tapping replaces it with "Cleared *n*". A row titled
"Reset cache" reading "184 MB" on the right is ambiguous about which of the two is
the value.

Honest limitation: the number is `URLCache.currentDiskUsage` only. `NSCache`
exposes no aggregate size — `totalCostLimit` is a limit, not a reading, and the
cost we set per entry is an estimate of decoded bytes, not a measured one. So the
figure under-reports by whatever is currently decoded in RAM. Reporting the disk
number alone is closer to true than summing a real number with a guess.

There is no confirmation. Clearing an image cache is free to undo — the next scroll
refetches — and an alert for a harmless action trains the user to dismiss alerts
without reading.

## 4. Resync library

Calls `SyncEngine.refresh(libraryId:)`, which **empties the index** and re-pages
`/Items` from the start (doc 06 §5.5 — it used to be additive, which left photos
deleted on the server in the grid forever). The alert says the grid empties and
fills back up, because it does.

A catch-up may be running when Resync is tapped — one starts on every return to
the foreground, and it can hang for the 15 s request timeout on an unreachable
server. `refresh` used to return silently on `isRunning`, which a catch-up also
sets, and the grid then showed an "Indexing…" banner nothing would ever clear.
It now cancels the catch-up first. The grid's banner logic reads
`SyncEngine.isSyncing` (a full sync, not a catch-up) wherever it meant that.

This one *does* confirm, ratified in chat. The pass costs minutes and heat on an
A7, and unlike the cache reset it cannot be undone by waiting.

The alert names a count when one is known:

```swift
let known = max(Preferences.syncTotal, services.store.count())
let scope = known > 0 ? "all \(known) photos" : "the whole library"
```

`Preferences.syncTotal` is the server's reported total from the last pass, and the
store count is what actually landed. Taking the max means a resync interrupted
halfway still quotes the real library size rather than the partial one.

The card dismisses itself after triggering, and the grid shows its "Indexing…"
banner — the same banner the first sync uses, so there is one indexing affordance
in the app, not two.

### What it does not fix

Deletion *between* resyncs. A catch-up only adds and updates, so a photo removed on
the server stays until the next Resync or sign-out. Detecting it incrementally means
diffing the full server id set against the local one, which is not in L1.

## 5. Sign out

Unchanged from L1.1b: `POST /Sessions/Logout` first, local wipe second. Network
before local, or the token lingers in the server's device list with no way to
revoke it from the phone. The wipe clears credentials, preferences and the index;
the image caches go with it.

**The wipe happens whatever the server says, but a failure is no longer silent**
(2026-11-20). Refusing to sign out while the server is unreachable would trap the
user on a server that may be gone for good, so the local wipe stays unconditional.
What changed is that `AppServices.signOut` now reports whether the session is dead
on the server, and when it is not, the card shows a "Server not reached" alert
before leaving, naming the Jellyfin dashboard's Devices page as the place to
revoke it. Three outcomes count as dead: a 2xx (the server deleted the device), a
401 (the token was already rejected), and `notAuthenticated` (the app holds no
token any more, normally because a 401 already cleared it, so there is nothing
left to revoke from here). Everything else — unreachable, a transport error, any other status —
means the server may still accept the token, and a Jellyfin token never expires.
Retrying later was rejected: it would mean keeping the token after sign-out, the
one thing sign-out promises not to do. The alert also says that signing back in
to the same account from this iPhone revokes it, since the server logs out every
earlier token for the same `DeviceId` (doc 04 §3).

**It confirms, with a destructive button** (ratified). Sign out is one tap on a
row inside a card that also holds a harmless cache reset — the row is red, but
red is a colour, not a speed bump. The alert uses
`UIAlertAction.Style.destructive`, so the confirming button is itself red, unlike
Resync's `.default`; that is the whole difference in weight between the two
alerts, and it is deliberate. Resync costs time, sign out costs the index.

The message names the count, on the same argument as §4 — "The 18 432 photos
indexed on this device are deleted" is a number the user can weigh, where "your
data will be removed" is not — and it says explicitly that **nothing on the
server changes**, because "sign out wipes the index" is otherwise easy to read as
"sign out deletes my photos".

**The card leaves the way it arrived.** The completion used to call
`detachFromParent()`, which is the non-animated half of the pair, so the card
vanished a frame before the root cross-fade started. It now assigns
`onDismissed = onSignedOut` and calls `dismissCard()`: the base class already
slides the card out and fires `onDismissed` in the completion, so the sign-out
hook rides the existing animation instead of racing it.

**The card cannot be closed while it signs out.** The completion is the only thing
that routes back to Connect, and it is held `[weak self]` by the card. Against a
server that is unreachable without refusing — a host that is off, a home address
from somewhere else — the logout POST takes up to the 15 s timeout, and tapping
outside a card that says "Signing out…" is the natural reaction. The card then
deallocated, the wipe still ran, and the app sat on an empty grid with no session
until relaunch. `CardSheetViewController.allowsUserDismissal` gates the three user
gestures (dimming tap, swipe, close button) and leaves `dismissCard()` itself
alone, so the card's own completion still closes it.

## 6. About: the privacy policy and the version

Ratified in chat 2026-11-12, over a footer line under the last section and over a
row in the Account group.

**Why it exists.** App Store guideline 5.1.1(i): the privacy policy must be linked
in App Store Connect *and* reachable inside the app. The privacy manifest and the
"Data Not Collected" label do not stand in for it (doc 03 §5.4). The policy is
`PRIVACY.md` at the root of the repository, and the app opens its GitHub page.

**A section of its own.** A footer caption was the discreet option, but a
caption-sized target has to be padded up to 44 pt to be tappable. A row in Account
would put a document beside the one destructive action on the card. A last section
titled *About* is where iOS users look for legal text, and it gives a home to a
second row worth having anyway.

**The version row** reads `CFBundleShortVersionString (CFBundleVersion)`, e.g.
`1.0 (15)`. CI stamps `CFBundleVersion` from the run number (doc 03 §5.6), so on a
TestFlight build the row names the exact run, which is what a bug report needs; a
SERV2 build shows the tracked `1`. It is a `SettingsRowView` with
`isUserInteractionEnabled = false`: `isEnabled = false` would halve its alpha and
read as unavailable, and a control with no target still highlights on touch.

**`SFSafariViewController`**, over handing off to Safari, which leaves the app and
loses the card, and over a copy of the policy bundled and drawn natively, which is a
second copy to keep in sync and needs Markdown rendering that iOS 12 does not have
(`AttributedString(markdown:)` is iOS 15). SafariServices is a system framework
since iOS 9, and autolinking emits its load command, so the pbxproj is untouched —
the same as AVKit in doc 10. The sheet is presented from the card, which is a child
of the grid rather than a modal; `present` walks up to the presentation context,
as the card's alerts already do.

**The policy names the connection it causes.** Opening it is the one request the
app makes to a host other than the user's server and Apple's map tiles, so
`PRIVACY.md` and the README both say so.

**Review setup** (ratified in chat 2026-12-10, over a row in Backup and over the
Backup note's link shown at all times) is the first row of *About*. It reopens the
onboarding card (doc 20) at step 1, the plugin check, even when the server is
ready, then step 2: mode, older photos, photo access. It uses the same path as the
Backup note's *Set up your server ›*, which still appears only when something is
wrong: Settings closes, the card opens over the grid, and Done or the X leaves the
user on the grid. Like every row on the card, it has no chevron. iOS shows the photo
permission prompt only once, so the card cannot ask again; step 2 shows the state and
links to the Settings app.

**On the 5s the section sits below the fold.** §1.1's "fits outright" predates the
Backup section; the card now scrolls on the 5s, and the scroll indicator is the cue.

Device tests (5s): the card scrolls to *About* and the indicator shows there is more;
*Privacy policy* opens the GitHub page in the sheet, and Done returns to the card,
still open; *Version* reads `1.0 (1)` on a SERV2 build and the run number on a CI
build, and does not react to a tap; both themes.

## 6.1 Server disk (Backup section)

Ratified in chat 2026-12-10: its own group at the bottom of the Backup section, after
*Allow access to all photos* so that row stays next to the mode it explains. It was
chosen over the Storage section, which is about the iPhone's cache, and over the
identity header. The numbers describe the **disk holding the library**, which may also
hold movies, so the row says *Server disk*, never "your photos".

**Two sources, by role.**

| Who | Source | Shows |
|---|---|---|
| Administrator | `GET /System/Info/Storage` (Jellyfin 10.11 and 12, `RequiresElevation`), one extra request when the card opens | `2.8 of 4 TB` and a 4 pt bar |
| Anyone else | `freeBytes` in the plugin's `/UploadForJelly/Targets` answer, which the card already fetches (doc 11 §4) | `812 GB free`, no bar |
| Neither | — | the group is hidden |

If the admin request fails, for example with a 403 after the account lost its
administrator role, the card falls back to `freeBytes`. A 403 is not a 401, so it never
counts as a dead token.

**Reading `/System/Info/Storage`.** The app picks its own library by id, compared without
dashes and case. Each folder of a library carries `UsedSpace` and `FreeSpace` for the disk
holding it, or `-1` when unreadable. `DeviceId` cannot tell disks apart: on Linux it is the
folder path itself. So folders with identical numbers count once, as the same disk, and
different disks are added up. The numbers are right for the media disk. .NET's
`new DriveInfo(path)` on Unix keeps the path and calls `statfs` on it
(`DriveInfo.UnixOrDefault.cs`, `pal_mount.c`, release/9.0), and `statfs` answers for the
filesystem holding that path. The plugin's doc 02 §6 claimed the opposite; it is
corrected there.

**Look.** The top line is a 48 pt Settings row: *Server disk* on the left, the numbers
on the right in the caption style, with the unit written once when both share it
(`ByteCountFormatter`, `.file`, decimal like Finder). The bar is a 4 pt capsule inset
16 pt like the row titles: the track is `separator` and the fill is `textPrimary`.
VoiceOver reads the row as one element: "Server disk, 2.8 TB of 4 TB used".

**Almost full.** For an administrator, from 95% used: the bar turns `danger` and a
caption appears under it, *Almost full: backup stops when the disk is full.* For anyone
else there is no ratio, so the trigger is under 2 GB free, about 500 photos: the
number turns `danger` and the same caption appears. The plugin itself only answers
`INSUFFICIENT_STORAGE` once a write has failed with under 1 MB free.

## 7. Not done yet

- **Dark mode has only been seen on the iOS 12 5s.** It is correct there, but the
  "System" segment — the one path that cannot exist at that floor — has never been
  exercised on a real device. Re-check appearance on an iOS 15/18/26 device once
  the signed CI build can be installed.
- No "server details" beyond name and user — no version, no reachability check.
- No cache size cap exposed. `URLCache` has one in code; the user cannot change it.
- No per-item cache eviction, only the blunt clear.
- Resync cannot be cancelled once started, and there is no progress beyond the
  grid banner.
- No deletion detection, per §4.
