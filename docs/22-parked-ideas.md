# 22 — Parked: sharing from Photos, and a "backed up from this iPhone" badge

Two ideas raised on 2026-12-09 and parked by the user on 2026-12-10, after a first look.
**Both come after the first release**, not before it. Neither has code. This file keeps what was learnt so the next pass starts from it rather
than from zero. Each section ends with the decisions to take before building.

---

## 1. Share from Photos to Jellypic

**The ask.** Select photos in Apple's Photos app, tap Share, pick Jellypic, and have them
uploaded: a shortcut that skips opening the app and its picker.

**What it takes.** A Share Extension, the only way into the Photos share sheet; a
document-type "Open in" does not appear there. Extensions exist since iOS 8, so the floor
is not the obstacle.

### What was found (desk research only, nothing tested on a device)

**The extension does not receive the original.** This is the finding that matters, because
the whole upload contract rests on the SHA-256 of the original's bytes (doc 11 §2, §5).

- Photos hands the extension a **temporary export**, a file under
  `PhotoData/OutgoingTemp/`, not the library file
  (developer.apple.com/forums/thread/68311).
- **The share sheet's Format option decides the bytes.** Apple's user guide gives
  *Automatic* ("the best file format for the destination"), *Current* ("prevent a file
  format conversion") and *Most Compatible* ("may convert to JPEG or MOV"); see
  support.apple.com/guide/iphone/iphf28f17237/ios. Third-party extensions received
  **JPEG under the default Automatic** and HEIC under Current
  (github.com/zackb/tether/issues/267). Nextcloud's extension got HEIC→JPEG on iOS 13
  even with *All Photos Data* on (github.com/nextcloud/ios/issues/963).
- ***All Photos Data*, the original with its edit history, is AirDrop-only.**
- **Location off rewrites the file**, so the hash changes. This is inferred: the metadata
  has to be stripped from the bytes.
- **Edited photos** arrive as a fresh render. **Live Photos** give the still only: loading
  `com.apple.live-photo` in an extension has been broken since iOS 9.1
  (developer.apple.com/forums/thread/22132).
- **There is no API that gives the extension the `PHAsset.localIdentifier`.** It cannot
  go back to the library for the original. Matching by date or name is a heuristic.

**Consequence.** A photo shared with the default settings would reach the server as a JPEG
with a different hash. The app's own path (Automatic, the older-photos pass, or a later
pick with `+`) would then send the real HEIC as well, leaving two copies. It would also
break the README's "originals are sent byte for byte".

### What it would cost

- **Signing.** The extension needs its own bundle id (`com.rousseaddict.jellypic.share`,
  which must be prefixed by the app's), App ID and provisioning profile. Add an App Group
  on both IDs. CI goes from one profile to two, and the `ProvisionedDevices` check must
  cover both. Sign the appex first with its own entitlements, then the app, never
  `--deep`. The appex's `CFBundleVersion` must equal the app's (ITMS-90473), so the
  `run_number` stamp must patch both. No `Frameworks/` inside the appex.
- **The token.** It sits in the app-ID keychain group, which an extension cannot read. It
  has to be re-saved under a shared group: a migration, and doc 05's keychain traps apply.
  Adding `keychain-access-groups` to the app also moves where *new* items are saved by
  default.
- **Settings.** The server address and library live in `UserDefaults.standard`, which the
  extension cannot see. They move to `UserDefaults(suiteName:)` with a migration.
- **Background uploads.**
  - Use a separate session identifier per process; only one process can be connected to a
    session at a time.
  - The app must reconnect to the extension's session, handle its events, invalidate it,
    and only then call the completion handler (Quinn, forums threads 44900 and 76659).
  - Background transfers are treated as discretionary, so they may be deferred.
- **Memory.** About 120 MB was reported in 2019–2020; there is no official figure, and the
  figure on the 1 GB 5s is unknown. Never decode the image: copy the file and hash it in
  chunks.
- **Store floor.** App Store Connect has rejected `MinimumOSVersion` 12 since about
  September 2026 (forums thread 845219). The appex would follow the store build's 15.0.

### A cheaper alternative, also parked

A Home Screen quick action, *Send photos*: long-press the icon and the app opens on the
picker. It works on iOS 9+, needs no new target and no signing change, and sends the true
originals, so dedupe holds. The user chose not to build it on 2026-12-10.

### Before building

1. **Test on a device before any design.** Build a throwaway extension that only logs
   `registeredTypeIdentifiers`, file name, size and SHA-256 for each type Photos offers.
   Compare the hash with the app's for the same photo, across iOS 15/18/26 × Format
   Automatic/Current × Location on/off × an edited photo and a Live Photo. The 5s (ad-hoc)
   only answers for iOS 12, and whether AppSync registers an ad-hoc appex is itself
   unknown. Recent iOS needs the signed path, which means creating the extension's App ID
   and profile first (an App Store Connect write: needs an explicit go).
2. **If the default gives JPEG**, choose one:
   - accept duplicates;
   - ask users to set Format: Current;
   - have the app match the shared photo back to its `PHAsset` and send the original
     instead. This is a heuristic, since no identifier is available.
3. **Choose who uploads:**
   - the extension, in its own background session: photos leave at once, with all of the
     above;
   - or an App Group inbox drained by the app's existing queue: simpler, but nothing moves
     until Jellypic is opened.

---

## 2. A badge on photos backed up from this iPhone

**The ask.** In Jellypic's grid of server photos, mark the ones this phone backed up, so
that a glance tells what came from here.

**Difficulty: low to moderate.** About a day without the history (below), plus a device
test. No change to the plugin, the server or the upload contract.

### What already exists

- **Uploaded files carry their hash in their name:**
  `<capturedAt>_<deviceSlug>_<16 hex of the SHA-256>.<ext>`, or
  `<deviceSlug>_<16 hex>.<ext>` when undated (doc 11 §7, §8).
- **`deviceSlug` cannot answer "this phone" on its own.** It is the `uname` machine
  (`iPhone6,2`), a model, not a device: two phones of the same model share it, and a
  replacement of the same model inherits it.
- **The index already holds the file name.** Jellyfin 10.11's `PhotoProvider` sets an
  item's `Name` to the embedded Title only when there is one (`Emby.Photos/PhotoProvider.cs`,
  checked at tag `v10.11.0`); otherwise the name is the file name, and iPhone photos rarely
  carry a Title. `PhotoItem.name` is stored, but the `Photo` value type the UI reads does
  not expose it.
- **The phone keeps no record of what it sent.** Doc 11 §5's local hash memo was never
  built (doc 12 §9).

### Plan

1. **Writer:** keep a persisted set of the 16-hex prefixes this phone knows are on the
   server, about 300 KB for 20 000 photos. Feed it where the hash is already in hand:
   - each upload completion, `created` true or false, both meaning the server has it (the
     task's request URL carries `sha256`, even after a relaunch);
   - each `/Have` answer of the older-photos pass: hashed and not missing.
2. **Index:** expose the name, or the prefix parsed from it, on `Photo`. No schema change,
   since the attribute is already stored.
3. **Grid:** a small badge when the prefix is in the set. A set lookup per cell costs
   nothing at 20 000 on the A7. The details card could add *Backed up from this iPhone*.
4. **Lifecycle:** clear the set at sign-out, like the queue, or keep it per server.
5. **Contract:** the reader would now depend on the plugin's file naming. Doc 11 §7 must
   then say the name format cannot change without a contract version.

### Limits

- **History.** Only photos sent after the feature ships get the badge, unless the library
  is hashed. Hashing means reading every byte. The older-photos pass (W6) already does it
  and throws the hashes away, at **minutes per 500 photos on an A7** (doc 12 §14), so over
  an hour for 20 000 on the 5s, foreground only. Recent iPhones are much faster.
- **Meaning.** The badge says "this phone sent it, or found the server already had the
  identical file". It is provenance, not presence: it stays after the photo is deleted
  from the iPhone. An edit later made on the phone is a new hash; the server's old version
  keeps its badge and the edit gets its own once sent.
- **No badge, correctly:** photos from other tools or other phones, a photo with an
  embedded Title (its name is no longer the file name), and videos, which are not backed
  up.
- **Reinstall** loses the set; only a hashing pass rebuilds it.

### Before building

1. History: new uploads only, a one-time "find what this iPhone already backed up" pass,
   or keep the hashes whenever the existing older-photos pass runs.
2. The badge's glyph and corner, to agree in chat first: bottom-right holds the video
   duration.
3. Whether the details card also says *Backed up from this iPhone*.
