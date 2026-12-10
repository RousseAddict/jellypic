# 21 — Store screenshots, scripted on the CI simulators

App Store Connect requires at least one set of screenshots at an iPhone with Dynamic
Island size, 1179 × 2556 or 1206 × 2622 (18 §2.4). No iPhone at hand has a Dynamic
Island, and both Macs run Xcode 13, whose newest simulator is the iPhone 13. The CI
runner does have them: `macos-26` carries Xcode 26 and the iPhone 17 simulators, at
exactly the sizes Apple asks for. This document is the plan for producing the store's
screenshots there, from a script, against the demo server.

Status: **working since CI run 4, 2026-12-04: all four passes, 28 shots.** Chosen over resizing iPhone 13 Pro Max
shots and over borrowing a recent iPhone, in chat the same day; §10 records the decisions.

## 1. The shape

Three pieces, split the way the build already is:

- **`screenshots.sh`**, at the repository root beside `build.sh`. Every setting is an
  environment variable. For each device and each appearance it erases a simulator,
  sets the appearance and the status bar, runs the UI test, and checks the images it
  wrote. It runs on any Mac whose Xcode has the simulators asked for; in practice that
  is the CI runner. Like `build.sh`, it is tooling and is documented inline.
- **A UI test target, `jellypicScreenshots`**, that drives the app like a person would:
  it signs in to a server, shoots the scenes it is given in the order it is given, and
  signs out.
- **`.github/workflows/screenshots.yml`**, a separate workflow, manual only. Its inputs
  become the script's environment; it uploads the images as an artifact.

Nothing about the screenshots lives in the app. No launch argument switches on a
"screenshot mode", and no demo content is bundled: a hidden mode in the store binary is
what guideline 2.5.19 warns about, and the demo server already holds a library made for
being shown.

## 2. Settings

| Variable | Default | What it sets |
|---|---|---|
| `SHOT_SERVER` | `https://demo.rousseaddict.online` | the server typed on the connect screen |
| `SHOT_USERNAME` | `demo` | |
| `SHOT_PASSWORD` | none: **the script refuses to run** | from the environment, `.env.local` locally, the `SHOT_PASSWORD` secret on CI |
| `SHOT_LIBRARY` | `Photos` | the library picked after sign-in |
| `SHOT_DEVICES` | `iPhone 17 Pro,iPhone 17 Pro Max` | simulator device types, comma-separated |
| `SHOT_APPEARANCES` | `light` | `light`, `dark`, or `light,dark` |
| `SHOT_SCENES` | `grid,viewer,details,map,video,backup,settings` | what to shoot, in store order (§3) |
| `SHOT_LOCALE` | `en_US` | language and region, so month headers and dates do not follow the runner |
| `SHOT_STATUS_BAR` | `9:41` | the status bar's time; full signal, full battery. Empty leaves the simulator's own |
| `SHOT_SETTLE` | `2` | seconds to wait once a screen is up, for thumbnails and map tiles |
| `SHOT_OUTPUT` | `./screenshots` | where the images land; gitignored |
| `DEVELOPER_DIR` | the selected Xcode | as in `build.sh` |

**How they reach the test.** `xcodebuild test` hands every variable named
`TEST_RUNNER_<NAME>` to the test process, with the prefix removed. The script exports
`TEST_RUNNER_SHOT_*` and the test reads `ProcessInfo.processInfo.environment`. That is
the only channel: no settings file is written into the test bundle. The password stays
in environment variables; the run's `.xcresult` bundle is deleted, never uploaded.

## 3. Scenes

`SHOT_SCENES` is a comma-separated list of `name` or `name:argument`. Each image is named
`NN-name.png` after its position in the list, so the folder's order is the order to
upload in. The first three are the ones the store shows in search results.

| Scene | What it shows | Argument |
|---|---|---|
| `connect` | the first screen, the server address typed in | — |
| `backup` | the backup card that follows sign-in | the mode to select before the shot: `manual` (default), `off`, `automatic` |
| `grid` | the timeline, with month headers | a month to scroll to, `grid:2026-07`; default where the grid opens |
| `viewer` | one photo, full screen | which photo (below) |
| `details` | that photo's ⋯ card: date, place, camera | which photo |
| `video` | a video in the viewer, with its play button | a month to look in, `video:2026-06`; default the first video found from where the grid stands |
| `map` | the map, framed on every photo | — |
| `settings` | the Settings card, Backup section first | — |

`connect` and `backup` happen during sign-in, so they are shot then, wherever they sit
in the list; their file numbers still follow the list. Every other scene starts and
ends on the grid, so they can be listed in any order and repeated with different
arguments.

**Which photo.** An argument `N` means the Nth photo on screen, in reading order, where
the grid stands: at its top, or where the previous `grid` or `video` scene left it. The demo library is pinned (every file's SHA-1 is in
`demo-server/seed/library.yml`, doc 19), so the same list gives the same photos on every
run. `grid:2026-03,viewer:5,details:5` shows the fifth photo of March in both scenes.

**Selecting a mode in `backup`.** `manual` is the default because it puts `+` on the grid
for the scenes that follow, which shows backup without a word. `automatic` asks for photo
access; the script grants it beforehand with `simctl privacy grant photos`, so no system
alert appears in a shot.

**Signing out.** After the last scene the test signs out from Settings. The app posts
`/Sessions/Logout` before wiping its state, so CI runs leave no sessions behind on the
demo server. Each run also uses a fresh simulator, and with it a fresh device id.

## 4. Sizes and slots

| App Store Connect slot | Required | Simulator | Pixels |
|---|---|---|---|
| iPhone with Dynamic Island, medium | **yes** | iPhone 17 Pro (also iPhone 17, iPhone 16 Pro) | 1206 × 2622 |
| iPhone with Dynamic Island, large | replaces the next row | iPhone 17 Pro Max (iPhone Air: 1260 × 2736) | 1320 × 2868 |
| iPhone with Face ID, large | only without a Dynamic Island large set | — | not needed |

With both Dynamic Island sets, every smaller iPhone is filled by scaling down, which
App Store Connect does by itself; it never scales up. The default `SHOT_DEVICES` is
those two simulators. The iPhone Duo size Apple requires from April 2027 (18 §7) will be
one more name in that list.

## 5. Getting images the store accepts

- **Capture.** `XCUIScreen.main.screenshot()` gives the screen at device pixels. The test
  redraws it into an opaque, standard-range renderer at the same scale and writes the
  PNG straight to `SHOT_OUTPUT/<device>/<appearance>/`: a simulator process can write
  to a path on the Mac. Opaque means no alpha channel, which App Store Connect refuses;
  standard range means 8-bit sRGB rather than the simulator's wide colour. If writing
  to the Mac turns out not to hold on the runner, the fallback is
  `xcrun xcresulttool export attachments`, which needs no third-party tool.
- **Clean state.** A simulator is created for each device-and-appearance pass and
  deleted after it, on any exit: no token in the keychain, no index, the backup card
  shown, the theme on System.
- **Signing.** The simulator build is signed ad hoc (`CODE_SIGN_IDENTITY=-`). Unsigned,
  it would carry no entitlements, and the keychain refuses the token without them
  (-34018).
- **Appearance.** `simctl ui <device> appearance light|dark`. The app follows it because a
  fresh install's theme is System.
- **Locale.** The app is launched with `-AppleLanguages (en) -AppleLocale en_US`, read
  from `SHOT_LOCALE`; that sets the argument domain of `UserDefaults`, not the app's own
  settings.
- **Status bar.** `simctl status_bar <device> override` with the time, full Wi-Fi and
  cellular bars, and the battery at 100 % *discharging*: *charged* draws it green with a
  bolt on iOS 26, where the plain full battery is what Apple's own screenshots show.
- **Check.** The script reads each image with `sips` and fails unless its size is one of
  the slots in 18 §2.4, it has no alpha channel, and there are as many images as scenes.
  A failed pass leaves `failure.png`, the screen at the moment the tour gave up.

The shots show what the store build looks like on iOS 26. Both are linked against the
iOS 26 SDK, and the link-time SDK decides the system controls' appearance, not the
deployment target, so the simulator does not need the store build itself.

## 6. What changes in the app: accessibility labels, nothing else

The test finds controls the way VoiceOver does. Text buttons ("Continue", "Use this
library", "Done") and the text fields already have names. The drawn icon buttons do not:
`GlyphButton` and `FloatingButton` are `UIControl`s, not `UIButton`s, so today they are
silent to VoiceOver and invisible to a UI test.

Every icon button gets an accessibility label, agreed in chat on 2026-12-03, and is made
an accessibility element with the button trait (and the not-enabled trait while
disabled). `label` is a required argument of both classes, so a new icon button cannot
be added without a name.

| Where | Button | Label |
|---|---|---|
| Grid | person | Settings |
| Grid | map | Map |
| Grid | `+` | Send photos |
| Viewer | X | Close |
| Viewer | ⋯ | Details |
| Viewer | play | Play |
| Every card | X | Close |
| Map, place sheet, picker | X | Close |
| Details card | share, stop, trash | Share, Stop download, Delete |
| Connect and backup cards | back arrow | Back |

*Send photos* matches the picker's own *Send* pill; *Details* says what opens, where the
generic ⋯ convention, *More*, would not. The test taps eight of them; the rest were
labelled in the same pass so VoiceOver does not find half the icons named.

Labels rather than identifiers, deliberately. An identifier is a hook only a test ever
reads, shipped in the store binary. A label is what a VoiceOver user hears, so the same
change is the first step of the VoiceOver item left open in the audit (F7, AS-5). It
does not make the app VoiceOver-ready: the Accessibility Nutrition Labels stay empty
(18 §2.5).


## 7. Project and CI

- **Target.** `jellypicScreenshots`, a UI testing bundle with `TEST_TARGET_NAME =
  jellypic`, `GENERATE_INFOPLIST_FILE = YES`, deployment target 15.0, bundle id
  `com.rousseaddict.jellypic.screenshots`, its sources in `jellypicScreenshots/` beside
  `jellypic/`: `ShotSettings` reads and checks the environment, `Tour` drives the app,
  `ScreenshotTests` is the one test. Hand-written `project.pbxproj` entries like the rest, and the same rule as
  the app: no comments in its sources.
- **Scheme.** The target is added under `<Testables>` only. The build action still lists
  only the app, so `./build.sh` and the build job never compile it, and Xcode 13 on SERV2
  is not involved.
- **Workflow.** `screenshots.yml`, `workflow_dispatch` only, on `macos-26` with Xcode 26.6.
  Inputs: devices, scenes, appearances, defaulting to the script's defaults. Inputs reach
  the script through `env`, never interpolated into a script body (the rule `build.yml`
  already follows). The one secret is `SHOT_PASSWORD`. First-party actions only:
  `actions/checkout`, `actions/upload-artifact`.
- **Why a separate workflow and not a job in `build.yml`.** `build.yml`'s rule is one build
  with signing as a single trailing step, so the certificate is exposed to exactly one
  step. A screenshot run needs neither the certificate nor the App Store Connect key, and
  a separate file keeps them out of its reach entirely.
- **Not reused: `build.sh`.** The screenshots need `xcodebuild test` against a simulator,
  not the device build `build.sh` makes and signs. The two share no logic to duplicate.
- **This Mac.** The script runs anywhere. Here, with Xcode 13, it can only reach the
  iPhone 13 simulators: no Dynamic Island size, so no use for the store.

## 8. Where the images go: an artifact, not the repository

Each run uploads `SHOT_OUTPUT` as an artifact named after the run number and commit,
kept 90 days, the maximum for a public repository. Nothing is committed.

- **They are build output.** The images follow from the commit, the pinned demo library
  and the workflow inputs. The IPA is not committed either.
- **Git keeps every version for ever.** Two devices, eight scenes and two appearances are
  about thirty images at one to three megabytes each, per regeneration. In a public
  repository that is weight in every clone, for good.
- **App Store Connect keeps what was submitted**, and it can be downloaded from there.
  That is the record of what shipped.

The exception, if it ever comes up: images for the README. Those would be two or three
chosen by hand and compressed, committed under `docs/`, a decision of their own.

## 9. Trial run on SERV2, and what is left for CI

Before any CI run, the whole tour ran on SERV2 (Xcode 13.2.1, an iPhone 13 Pro Max
simulator on iOS 15.2) against the demo server, on 2026-12-03: seven images at
1284 × 2778, no alpha, the right count, then sign-out. That size is the Face ID slot,
not the required one, so the run proves the tour and not the deliverable. What it
settled:

- **A simulator process can write to a path on the Mac.** `failure.png` and the shots
  landed in `SHOT_OUTPUT`; the `xcresulttool` fallback is not needed.
- **The opaque redraw has no alpha channel**, as `sips` reads it.
- **The status bar override holds** (9:41, full bars), at least on iOS 15.2.
- **Map tiles were in by the end of the default two-second settle.**
- **Tapping a text button works** ("Use this library", "Done"), **except *Continue* with
  the keyboard up**: the first run stopped there, the tap never reaching the app. The
  server and password steps now submit with the return key, which the connect screen
  wires to the same action (`onSubmit`) and which is what a person types anyway.
- **On failure the tour also writes `failure.txt`**, the app's accessibility tree, which
  shows the labels the test actually sees. Secure fields are masked in it.

Still to find out on the runner: the exact simulator names (the script lists the device
types it found and stops with that list when a name is missing), and anything iOS 26
does differently from iOS 15.2.

The trial's shots also showed two things worth tuning through the scene list rather
than the code: the default `viewer` photo is a landscape, so the full-screen shot is
mostly white bands (`viewer:N` picks a portrait one); and behind the `backup` card some
thumbnails are still loading, since that card appears while the grid indexes.

### First CI run, 2026-12-04 (run 1, `1a680e7`)

Dispatched with light and dark on both default devices. The device names were right
(`iPhone 17 Pro`, `iPhone 17 Pro Max`, runtime iOS 26.5), the build and the sign-in went
through, and all four passes failed at the backup card. The cause was **iOS 26's "Save
Password?" prompt**: after a sign-in through fields typed `.username` and `.password`, the
system offers to save the password, and its sheet covered the card. iOS 15.2 never offered
it, which is why SERV2 did not see it. It arrives anywhere from the card's appearance to a
few seconds later, so in one pass the backup shot was taken and the prompt then ate the tap
on *Done*.

The tour now answers it the way a person would: after *Use this library* it waits up to
15 s for a sheet labelled *Save Password?* and taps *Not Now*, and every wait for an
element dismisses it too, wherever it lands. The prompt belongs to the app's own
accessibility tree (`app.sheets`), not to SpringBoard. Nothing in the app changes: saving
the password is a feature for real users.

The one shot taken, `06-backup.png` at 1320 × 2868 with no alpha, confirmed the size and
the opaque redraw on iOS 26.

### Second CI run, 2026-12-04 (run 2, `240b6c4`)

Both iPhone 17 Pro Max passes, light and dark, went through: fourteen shots at
1320 × 2868, no alpha, thumbnails and map tiles loaded. That is the Dynamic Island large
slot. Both iPhone 17 Pro passes, the required medium slot, stopped one screen earlier:
the library was ticked and *Use this library* was tapped, but the tap did nothing. It is
the same kind of miss as SERV2's *Continue*: the connect screen ignores its button while
it moves between steps (`primaryAction` guards on `isMoving`), and on the faster runner
the tap landed inside that window.

The tour now **presses** its text buttons (*Use this library*, *Done*): it taps, and if
the label is still there five seconds later it taps again, up to four times. A second tap
is safe because the screen ignores the button while it loads. Retrying is what a person
does; making the app accept a tap mid-transition would change it for real users.

The runner's time zone is UTC, so a photo's time in the details card reads four hours
later than in SERV2's shots (Eastern time). The store shows whatever the image says;
nothing to fix.

### Third CI run, 2026-12-04 (run 3, `a285fb1`)

**Both light passes went through**: seven shots at 1206 × 2622 (the required medium
slot) and seven at 1320 × 2868, every one without alpha. With light as the default
(§10), that is every size App Store Connect asks for. The dark passes failed, on two
timing faults the light passes happened to escape:

- **The press stopped early.** It took "the label is no longer hittable" for "the screen
  moved on", and the *Save Password?* sheet, arriving over the library step, made the
  label unhittable. The tour then dismissed the sheet and waited for a backup card on a
  screen that had never moved. A press now dismisses the sheet before each check and
  succeeds only when the label is **gone**.
- **A UI query timed out** during the video search. Each scroll step queried the whole
  app dozens of times: the band's position, then each cell's existence, hittability and
  frame, then each cell's labels, every one a fresh snapshot of a full grid. The grid is
  now read from **one snapshot per check** (`XCUIElement.snapshot()`): cells, month headers
  and the video badge come out of that tree, cells are tapped at their frame's centre,
  and the band's bottom edge is measured once, when the grid first appears.

### Fourth CI run, 2026-12-04 (run 4, `9f41c79`): green

All four passes went through: 28 shots, seven per device and appearance, at 1206 × 2622
and 1320 × 2868, none with alpha. The snapshot-based grid and the press that waits for
its label to go were compiled for the first time by this run (no Xcode on the Mac, SERV2
refusing writes) and worked as written. On the iPhone 17 Pro the grid has three columns,
four on the Pro Max; iOS 26 draws the map in its new, more saturated style.

What is left is taste, through the scene list: the default `viewer` photo is a
landscape, so its shot is mostly empty backdrop; a portrait photo (`viewer:N`) would fill
the screen.

## 10. Decisions before building

Ratified in chat on 2026-12-03, all five as proposed:

1. The default scene list and its order (§2).
2. Light only by default, dark on request (§2).
3. `backup` selecting Manual by default (§3).
4. Labels rather than identifiers (§6), worded as in the table there.
5. Artifact only, 90 days (§8).
