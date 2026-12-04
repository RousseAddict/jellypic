# jellypic

iPhone photo backup + Photos-like browsing on top of a self-hosted Jellyfin.
Two halves, built separately: **Reader** (iOS browse app) and **Writer** (uploader/ingest).
Design notes in `docs/`.

## Layout

```
build.sh  CLAUDE.md  docs/
jellypic/                        <- PROJECT_DIR
  jellypic.xcodeproj/
    project.pbxproj              hand-written, no XcodeGen/Tuist (zero deps)
    xcshareddata/xcschemes/      REQUIRED: xcodebuild -scheme needs a *shared* scheme
  jellypic/
    AppDelegate.swift  RootViewController.swift
    Info.plist  LaunchScreen.storyboard  Assets.xcassets/
```

`LaunchScreen.storyboard` is load-bearing, not cosmetic: without it iOS runs the app
letterboxed in a legacy-sized window on anything newer than an iPhone 8.

## Build

```sh
./build.sh                                   # sync + build on SERV2 -> ~/Desktop/jellypic.ipa
CONFIGURATION=Release ./build.sh             # release build
DEPLOYMENT_TARGET=15.0 ./build.sh            # raise the floor
SYNC=0 ./build.sh                            # build SERV2's copy as-is
BUILD_HOST= ./build.sh                       # build on this machine (CI runner)
```

Every setting is an env var: `PROJECT_NAME SCHEME CONFIGURATION DEPLOYMENT_TARGET
ARCHS SDK SIGN_IDENTITY DEVELOPER_DIR REMOTE_BASE OUTPUT_IPA BUILD_HOST BUILD_PASS
SYNC LOCAL_PROJECT_DIR`. `BUILD_HOST=` (empty) switches from ssh to a local build —
that is the CI path.

**This repo is the source of truth. SERV2 is only a build slave**, synced by rsync on
every run. Never edit on SERV2: it is not under git and the next build overwrites it.

**No credentials in tracked files.** `BUILD_PASS` comes from the environment, or from
`.env.local` (gitignored, `chmod 600`, sourced automatically by `build.sh`). The script
refuses to run rather than fall back to a default. `sshpass` is invoked as
`-eSSHPASS` — attached, never `-p`, which would expose the password in `ps` output.

## CI

`.github/workflows/build.yml`, one job on `macos-26` (Xcode 26.6, arm64):

| Entry point | Result |
|---|---|
| push to `main` | ad-hoc signed, automatic |
| manual, any branch | ad-hoc signed — dispatch on a PR's head branch to build that PR |
| manual on `main` + `sign` | same build, re-signed with the Apple certificate |
| manual on `main` + `sign` + `testflight` | same signed IPA, validated then uploaded to ASC |

**The build is identical in all four cases; signing is a single trailing step.**
The certificate is therefore exposed to exactly one step, and the signed IPA comes
from the very binary verified in the step above it. Never move signing earlier or
split it across steps. The upload runs *after* the keychain is destroyed —
`altool` needs the IPA, not the certificate.

`testflight` is a **separate input from `sign`**, not a mode of it: an upload is
irreversible (build number consumed, build visible in ASC), so the store signing
path has to be exercisable without sending anything. It is refused unless `sign`
is on, the configuration is `Release`, and the profile omits `ProvisionedDevices`
— the only reliable discriminator of an App Store profile from an Ad Hoc or a
Development one, the profile's *name* being free text.

`CFBundleVersion` is stamped from `github.run_number` **before** the build; after
it, the patch would invalidate the signature `build.sh` just applied. The tracked
value of `1` is good for exactly one upload ever.

CI reuses `build.sh` with `BUILD_HOST=` and `REMOTE_BASE=$GITHUB_WORKSPACE` — the
same script as local development, no duplicated build logic.

**No third-party actions.** Importing a signing certificate through unaudited
third-party code is not acceptable; the keychain work is plain `security` calls.
Only `actions/checkout` and `actions/upload-artifact` (first-party) are allowed.

Secrets: `APPLE_CERT_P12_BASE64`, `APPLE_CERT_PASSWORD`,
`APPLE_PROVISIONING_PROFILE_BASE64`, plus `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID`,
`ASC_API_KEY_P8_BASE64` for the upload. Entitlements, team id and bundle id are
read out of the provisioning profile itself, so they cannot drift from it. The
upload authenticates with an App Store Connect API key, never an Apple ID and an
app-specific password: it is independently revocable, role-scoped, and carries
no 2FA.

**Store screenshots** come from `.github/workflows/screenshots.yml`, manual only: it
runs `screenshots.sh`, which drives the `jellypicScreenshots` UI test on the runner's
iPhone 17 simulators against the demo server. A separate workflow so it never sits
next to the signing secrets; its one secret is `SHOT_PASSWORD`. The images are an
artifact, never committed. The test target is only under the scheme's `<Testables>`,
so `build.sh` never compiles it. See `docs/21`.

## Toolchain reality

| | value |
|---|---|
| Build machines | SERV2 + this Mac, both **macOS 11** |
| Xcode | **13.2.1**, SDK ceiling **iOS 15.2** |
| Deployment floor | **iOS 12.2** (iPhone 5s test device runs 12.5.7) |
| Daily devices | iOS 15, 18, soon 26 |

Xcode 26 requires macOS 15+, so **CI is the only route to a modern SDK**. Until then
no API above iOS 15 exists, whatever device the app runs on.

Deployment-target floors, verified 2026-09-16: Xcode 13 → iOS 9 · Xcode 26 → **iOS 12
still allowed** (type it manually, the UI only offers 15+) · Xcode 27 → **iOS 15, below
is rejected outright**. So the floor survives the move to Xcode 26 and only dies
at Xcode 27 — by which point the 5s is out of scope anyway.

No Swift-runtime patching here (unlike the iOS 6 apps in `~/Documents/ios6-app/`):
no `-toolchain`, no dylib swap, no `vtool -set-version-min`. The Swift ABI ships in
the OS since iOS 12.2; below that Xcode embeds the runtime itself.

**The floor is 12.2, not 12.0, and that digit is load-bearing.** 12.2 is where
the Swift ABI enters the OS, so it is the lowest floor that can ever ship
without an embedded runtime — and an App Store IPA carrying embedded Swift
dylibs must also ship a `SwiftSupport/` directory, which only
`xcodebuild -exportArchive` emits, not the `zip -r Payload` the CI does. The 5s
runs 12.5.7, so 12.2 loses no device. **Do not lower it back to 12.0 for
tidiness.** `LEGACY(ios12)` markers are unaffected — every one is about an API
added at 13 or later.

**The two build machines disagree at 12.2 and that is expected**, measured on
one commit: Xcode 13.2.1 still embeds 20 dylibs (66 MB IPA), Xcode 26.6 embeds
none (1.0 MB). `ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES` is unset, so each Xcode
applies its own default. Only CI can build a submission, so the store path is
clean and SERV2 stays sideload-only. CI **asserts** `Frameworks/` is absent.
See `docs/03` §5.2.

## Legacy plumbing

The iOS 12 floor is a **test-device concession**, not an architecture. Keep everything
it forces on us in named, swappable seams so the migration is a delete, not a rewrite.

**Mark every such site with `// LEGACY(ios12):` + the version that frees it.** One
`grep -rn "LEGACY(ios12)"` must return the entire migration surface. No exceptions.
Where the constraint dictates a *shape* rather than a call — a whole protocol, a whole
file of hand-drawn glyphs — the marker goes above the declaration it condemns and says
so. A site-only reading of this rule is how three of the four rows below went unmarked.

What the floor actually costs, and where it must stay contained:

| Constraint | Freed at | Containment rule |
|---|---|---|
| No `async/await` (Swift Concurrency back-deploys only to 13) | iOS 13 | Every request is declared on the `JellyfinAPI` protocol, so there is exactly one implementation to swap. **The closures are not contained beyond that: the protocol itself is the closure API and call sites see it** — 8 of them, in `ConnectViewController`, `PhotoDetailsViewController`, `AppServices`, `SyncEngine`, `ImageLoader`. Hiding them would mean hand-rolling a `Task` equivalent, which is not worth it at zero dependencies. **This is the main irritant; the migration rewrites those call sites, it does not delete one file.** |
| No SwiftUI | iOS 13 | UIKit only. Not pure debt: see below. |
| No SwiftData | iOS 17 | `PhotoStore` + `PhotoTimeline` protocols, implemented by `CoreDataPhotoStore` / `CoreDataTimeline` in one file. The UI reads a `Photo` value type, never an `NSManagedObject`, and `import CoreData` appears in exactly two files, both under `Index/` — `grep -rn "import CoreData" jellypic/` is the check. |
| No SF Symbols | iOS 13 | Glyphs are hand-drawn `CAShapeLayer` paths, confined to `Design/Icons.swift` and `Design/FloatingButton.swift`. |
| No `.navigationTransition(.zoom)` | iOS 18 | Hand-rolled `UIViewControllerAnimatedTransitioning`, one file. |

**Not** legacy debt, do not "fix" these on migration:
- **`UICollectionView` for the grid** is the correct permanent choice — `LazyVGrid`
  degrades past ~10k items, and this library is meant to exceed that.
- **`UIScrollView` in a pinch-zoom view** — SwiftUI still has no native equivalent;
  Photos itself does this.
- **`URLCache` / `NSCache`** — fully available on iOS 12, zero compromise.

Availability policy: the SDK ceiling makes it *impossible* to reference an iOS 16+ API
today, so there is no risk of accidental use. When the SDK rises, add capability behind
`if #available(iOS 17/18)` — **do not raise the floor to get a feature.** The floor
moves only when a toolchain forces it.

## Migration checklist

1. **CI on Xcode 26** — `BUILD_HOST= DEVELOPER_DIR=…/Xcode-26.app/… ./build.sh`.
   Keep `DEPLOYMENT_TARGET=12.2`. Nothing in the legacy table changes yet; the win is
   SDK 26, so `if #available` enhancements become possible for the iOS 18/26 devices.
   Expect the legacy (non-Liquid-Glass) appearance on iOS 26 — that is the SDK link
   version talking, and is fine for a sideload.
2. **Xcode 27 forces the floor to 15.0** — the 5s drops out. Now `grep LEGACY(ios12)`
   and clear it: async/await client, SwiftData or keep Core Data, native transitions.
3. Keep the grid and the zoom scroll view. They were never the compromise.

## Conventions

**No comments in the Xcode project.** Not in the Swift sources, not in `Info.plist`,
not in the storyboards. No doc comments, no `///`, no section banners, no
explanatory prose. Code must read on its own; if it cannot, rename things or split
the function.

The single exception is `// LEGACY(ios12):` markers — they are load-bearing, since
`grep -rn "LEGACY(ios12)"` is the migration surface. Keep them to one line and put
the reasoning in `docs/`.

Anything worth remembering goes in `docs/` as a reference, not in the code. Project
rationale lives in `docs/03-xcode-project.md`. `build.sh` is exempt: it is tooling,
not the app, and stays documented inline.

**Commits carry no co-author trailer.** No `Co-Authored-By:`, no "Generated with"
footer, no tool attribution of any kind. Commit messages are the change and its
reason, nothing else.

- Zero third-party dependencies. `URLSession`, `URLCache`, `NSCache`, Core Data, UIKit.
- Jellyfin auth header (10.11+): `Authorization: MediaBrowser Token="…", Client="…",
  DeviceId="…", Version="…"`. `X-Emby-*` is legacy and can be disabled server-side.
- Sort photos on `PremiereDate`, never `DateCreated` — see `docs/` for why.
- Logout must `POST /Sessions/Logout` before wiping local state.
