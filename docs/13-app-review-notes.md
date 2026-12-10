# 13. App Review notes and the demo server

Jellypic is useless without a Jellyfin server. A reviewer who opens it sees a
text field asking for an address they do not have. That is an instant 2.1
"unable to review" unless the review notes hand them a working server — this is
the single largest compliance cost of a self-hosted client, and the only one
that is not a bundle setting.

## 1. The official Jellyfin demo does not work for us

Checked 2026-09-26 by authenticating against it with Jellypic's own 10.11 header:

| | |
|---|---|
| `https://demo.jellyfin.org/stable`, user `demo`, empty password | HTTP 200, token issued |
| Server | "Stable Demo", version 12.1.0 |
| Libraries | Movies · Music · Playlists · Shows |
| Items of type `Photo` | **0** |
| Items of type `Video` in a photo library | **0** |

Four reasons it is not usable, in order of severity:

1. **No photo library at all.** Since §5.2 of doc 05 removed the fallback, the
   library step now says "No library on this server holds photos" and the button
   goes dead — correct behaviour, and a reviewer who cannot get past step 3 files
   a 2.1. Before that change it was worse: the fallback would have let them
   through onto a permanently empty grid, which reads as a broken app.
2. **No `upload-for-jelly`**, so the whole Backup section reports "Requires the
   upload plugin on your server" — an advertised feature that cannot be
   exercised.
3. **It is not ours.** Pointing review at infrastructure we do not control means
   a re-review during someone else's downtime pulls the app.

Useful thing it did tell us: a demo only needs **one photo library**. No
transcoding, no media library, no users. That is a very small machine.

## 2. What the demo server must actually be

- **One library, typed `Photos` or `Home videos`** — those are the only two
  `CollectionType`s `PhotoResolver` resolves photos in (doc 05 §5.2). If it is
  `Home videos`, `LibraryOptions.EnablePhotos` must be on, and the client cannot
  tell you if it is not: the library is listed, accepted, and indexes empty.
- **~150 photos.** Enough that the grid scrolls and the scrubber has travel,
  small enough that the first sync finishes while the reviewer is watching.
- **Capture dates spread over several months.** Month headers and the scrubber
  are most of what the grid *is*; 150 photos all dated the same afternoon makes
  the app look like a single unlabelled wall. The dates must be in EXIF —
  Jellyfin reads `DateTimeOriginal` into `PremiereDate`, and that is what we sort
  on (doc 06).
- **Some with GPS.** Without coordinates the map opens empty and looks broken.
  A handful of clusters in different places beats 150 points on one pin.
- **One or two videos**, so the duration badge, the play button and
  `PlaybackInfo` are reachable. Worth making one of them H.264 so direct play
  demonstrably works, since a "Needs converting" pill on every video invites a
  question.
- **JPEG.** HEIC needs `heic-for-jelly` on the server; do not make the demo
  depend on a second plugin to show any content at all.
- **An account that never expires.** App Store Connect's sign-in field says the demo
  account *"must not expire"*, and every update is re-reviewed with the same one.

Open question for whoever builds this: **is the upload plugin installed and the
library writable?** Leaving Backup unavailable is honest but shows a dead
feature. Making it writable means a publicly-credentialled endpoint that accepts
file uploads, on a server whose address is printed in App Store Connect. If it
is made writable, it wants a size cap and a periodic wipe.

## 3. The notes themselves

The server exists since 2026-11-23 (doc 19); the one placeholder left is the
password, which lives only in `demo-server/secrets.local.yml` and is pasted into
App Store Connect, never into a tracked file. Keep it short — review
notes are read fast — but specific: since 2026-10-16, guideline 2.3.1(a) says
*"generic descriptions will be rejected"*, which is why the walkthrough names every
feature and where to find it. Brought up to date with the app on 2026-11-13.

**Give a host name.** A private LAN address cannot be reached from Apple at all. A
public IPv4 address would work: on Apple's IPv6-only review network, `URLSession`
synthesises an IPv6 address from an IPv4 literal (guideline 2.5.5,
`18-app-store-submission.md` §4 — corrected 2026-11-13, this paragraph used to say it
could not). But a name survives a server move, is what an https certificate needs,
and with an AAAA record keeps NAT64 out of the path altogether. Plain `http://` with a
name reaches the server too.

**`https://` is recommended, not required.** Over plain HTTP to a host outside the
local network, the sign-in step shows a red warning under its subtitle — "Your
password will travel unencrypted" (`ServerURL.isPlaintextToPublicHost`). It blocks
nothing, but the reviewer would watch the app warn about its own demo, and a public
demo on HTTP weakens the ATS paragraph below, which argues that plain HTTP is a
local-network matter. Once there is a name, a free certificate costs little:
a reverse proxy such as Caddy in front of Jellyfin obtains one by itself.

> **Jellypic browses and backs up photos on a Jellyfin server that the user
> hosts themselves. It has no content of its own, so a demo server is provided.**
>
> Server address: `https://demo.rousseaddict.online`
> Username: `demo`
> Password: `<password>`
>
> **Getting in (about 30 seconds):**
> 1. On the first screen, type the server address **exactly as written above**
>    and tap Continue. The app tries port 8096 automatically if no port is given.
> 2. Enter the username and password, tap Continue.
> 3. Pick the library named `Photos`, tap "Use this library".
> 4. The photo grid appears and begins indexing. It is usable while it indexes.
>    The first time, a Backup card opens over it with Manual already chosen: tap
>    Done.
>
> **Where the features are.**
> - **Grid** — scroll for month headers; while scrolling, a scrubber appears on
>   the right edge and can be dragged.
> - **Viewer** — tap any photo. Pinch to zoom, drag down to dismiss, tap the
>   photo to hide or show the buttons. The ⋯ button opens the capture details,
>   with sharing.
> - **Map** — the map button at the top of the grid; photos with GPS are grouped
>   by place.
> - **Video** — the thumbnails with a duration badge are videos: open one and tap
>   the play button.
> - **Settings** — the person button at the top of the grid: Backup, appearance,
>   storage, account, and the privacy policy under About.
> - **Backup** — needs the Upload for Jelly plugin on the server, which is
>   installed on this demo server. Tap + at the top of the grid and choose
>   photos. Settings › Backup switches between Manual (you choose photos with +)
>   and Automatic (new photos, on Wi-Fi). When + is dimmed, tapping it says why,
>   for example that photo access was declined.
> - **Delete** — offered only to accounts the server allows to delete. The demo
>   account cannot; Settings › Account says which.
>
> **Photo library access.** Jellypic reads the photo library only to *upload*
> photos to your own server, and asks for it only when a backup action needs it:
> tapping +, choosing Automatic, or accepting to send older photos. Browsing the
> demo server needs no photo access at all, so the permission prompt can be
> declined and the app remains fully reviewable. Nothing is read from the library
> unless one of those actions is taken.
>
> **Limited access ("Select Photos") is supported.** Manual backup works on the
> selected photos, and the picker's *Add More* button opens the system's
> limited-library picker to change the selection. Following Apple's PhotoKit
> guidance, the app sets `PHPhotoLibraryPreventAutomaticLimitedAccessAlert` and
> offers that button instead of a prompt at every launch. Only Automatic is
> unavailable, because a photo taken later never joins a limited selection;
> Settings says so in one line and links to the Settings app, without asking
> again.
>
> **Why library access rather than the system photo picker.** Backing up the
> photo library is the app's core function, and Automatic backup has to find
> photos taken after it was turned on. The system picker only returns what is
> picked at that moment.
>
> **App Transport Security.** Jellypic connects only to a Jellyfin server whose
> address the user enters at runtime. Those addresses cannot be known in advance,
> and self-hosted Jellyfin servers are commonly plain HTTP on a local network, so
> no `NSExceptionDomains` list can be authored. The app warns the user before
> sending credentials in cleartext to a non-private host.
>
> **No account creation.** Accounts are created by the server's own
> administrator, outside the app.

These sentences carry an obligation:

- The ATS paragraph's last line is backed by `ServerURL.isPlaintextToPublicHost`
  (doc 03 §5.5). If that warning ever goes, the sentence goes with it.
- "Browsing needs no photo access" is true today because nothing on the read
  path touches `Photos`. It stops being true the moment a reader feature reads
  the library.
- The limited-access paragraph is backed by the `Info.plist` key and the picker's
  *Add More* (doc 12 §15), tested on iOS 18 on 2026-12-10. If either goes, so does
  the paragraph.
- The walkthrough names buttons and labels as they are on 2026-12-10. Re-read it
  against the app before every submission: two of its sentences had gone stale
  within two months (a "Send my latest photo" button that no longer exists, and
  grid buttons that no longer fade on scroll), and two more when Off was removed on
  2026-12-09 (Backup had to be set to Manual before + appeared).

## 4. Settled on 2026-11-23

Every question this section used to hold was answered by building the server;
doc 19 has the reasoning, this is the record.

- **Where the server runs:** an OVH VPS of the user's, built from
  `demo-server/` by one command, so a move or a rebuild is a re-run, not a
  reconstruction. It has to stay up for as long as the app is on the store: every
  update is re-reviewed against these same notes.
- **Backup is exercisable.** Upload for Jelly is installed from its catalogue and
  the demo library is opted in. HEIC for Jelly is installed too, and it is not
  optional once Backup is open: a reviewer's iPhone uploads HEIC originals, which
  would otherwise be accepted and never appear in the grid.
- **The demo account is not an administrator**, cannot sign in to anything but its
  one library, and **cannot delete**. The admin account cannot sign in from the
  internet at all.
- **Name and AAAA record:** `demo.rousseaddict.online`, A and AAAA, https.
- **The library is typed Home videos, not Photos** — the API cannot create the
  latter (doc 19 §4). §2's "typed Photos or Home videos" still describes what the
  app accepts.
