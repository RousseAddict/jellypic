#!/bin/bash
# screenshots.sh — App Store screenshots of jellypic, taken on iOS simulators
#
# Drives the app with the jellypicScreenshots UI test against a Jellyfin server
# (the App Review demo server by default) and writes one PNG per scene, per
# device, per appearance. Design and rationale: docs/21-store-screenshots.md.
#
# Needs an Xcode whose simulators have a Dynamic Island, which in this project
# means the macos-26 CI runner (.github/workflows/screenshots.yml): both Macs
# run Xcode 13, whose newest simulator is the iPhone 13.
#
# Every setting is an environment variable. The password is never stored here:
# it comes from the environment, or from .env.local (gitignored, sourced
# automatically), and the script refuses to run without it.
#
# Usage:
#   SHOT_PASSWORD=… ./screenshots.sh
#   SHOT_SCENES=grid:2026-03,viewer:5,details:5,map ./screenshots.sh
#   SHOT_DEVICES="iPhone 17 Pro" SHOT_APPEARANCES=light,dark ./screenshots.sh
#
# Scenes (SHOT_SCENES, comma-separated, name or name:argument):
#   connect          the first screen, server address typed in
#   backup[:mode]    the backup card after sign-in; mode off|manual|automatic,
#                    manual by default (it puts + on the grid for later shots)
#   grid[:yyyy-MM]   the timeline, scrolled to that month if given
#   viewer[:N]       the Nth photo on screen, full screen (default 1)
#   details[:N]      that photo's details card
#   video[:yyyy-MM]  the first video found, in that month if given
#   map              the map
#   settings         the Settings card
# connect and backup are shot during sign-in wherever they are listed; every
# other scene starts and ends on the grid, so order and repeats are free.
#
# Output: $SHOT_OUTPUT/<device>/<appearance>/NN-scene.png, NN being the
# scene's position in SHOT_SCENES: the folder order is the upload order. A
# failed pass leaves failure.png there, the screen at the moment it gave up.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
ENV_LOCAL="$ROOT/.env.local"
# shellcheck source=/dev/null
[ -f "$ENV_LOCAL" ] && . "$ENV_LOCAL"

SHOT_SERVER="${SHOT_SERVER:-https://demo.rousseaddict.online}"
SHOT_USERNAME="${SHOT_USERNAME:-demo}"
SHOT_LIBRARY="${SHOT_LIBRARY:-Photos}"
SHOT_DEVICES="${SHOT_DEVICES:-iPhone 17 Pro,iPhone 17 Pro Max}"
SHOT_APPEARANCES="${SHOT_APPEARANCES:-light}"
SHOT_SCENES="${SHOT_SCENES:-grid,viewer,details,map,video,backup,settings}"
SHOT_LOCALE="${SHOT_LOCALE:-en_US}"
SHOT_SETTLE="${SHOT_SETTLE:-2}"
SHOT_OUTPUT="${SHOT_OUTPUT:-$ROOT/screenshots}"
# ${VAR-default}, not ${VAR:-default}: an empty SHOT_STATUS_BAR is meaningful
# (= leave the simulator's own status bar), unlike leaving it unset.
SHOT_STATUS_BAR="${SHOT_STATUS_BAR-9:41}"
# The store build's floor (docs/18 §5), so the app under test is the one shipped.
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-15.0}"

PROJECT="$ROOT/jellypic/jellypic.xcodeproj"
SCHEME=jellypic
BUNDLE_ID=com.rousseaddict.jellypic
WORK="$ROOT/build/screenshots"
DD="$WORK/DerivedData"

# Every portrait size of the iPhone slots in docs/18 §2.4: Dynamic Island
# medium, Dynamic Island large, Face ID large. Anything else is refused rather
# than discovered at upload time.
ACCEPTED="1179x2556 1206x2622 1260x2736 1290x2796 1320x2868 1242x2688 1284x2778"

if [ -z "${SHOT_PASSWORD:-}" ]; then
  echo "ERROR: SHOT_PASSWORD is not set (the password of $SHOT_USERNAME on $SHOT_SERVER)." >&2
  echo "       Either:  echo 'SHOT_PASSWORD=…' >> $ENV_LOCAL" >&2
  echo "       or:      SHOT_PASSWORD=… ./screenshots.sh" >&2
  exit 1
fi

# Lists tolerate spaces around their commas; device names keep their own.
tidy() { echo "$1" | sed 's/ *, */,/g; s/^ *//; s/ *$//'; }
SHOT_DEVICES="$(tidy "$SHOT_DEVICES")"
SHOT_APPEARANCES="$(tidy "$SHOT_APPEARANCES")"
SHOT_SCENES="$(tidy "$SHOT_SCENES")"

# The test runs in the simulator, whose working directory is not this one.
mkdir -p "$SHOT_OUTPUT"
SHOT_OUTPUT="$(cd "$SHOT_OUTPUT" && pwd)"

IFS=',' read -r -a DEVICES <<< "$SHOT_DEVICES"
IFS=',' read -r -a APPEARANCES <<< "$SHOT_APPEARANCES"
IFS=',' read -r -a SCENES <<< "$SHOT_SCENES"

for appearance in "${APPEARANCES[@]}"; do
  case "$appearance" in
    light|dark) ;;
    *) echo "ERROR: appearance '$appearance' is neither light nor dark." >&2; exit 1 ;;
  esac
done

# Checked before the build so a typo costs seconds, not a compile.
for device in "${DEVICES[@]}"; do
  if ! xcrun simctl list devicetypes | grep -qF "$device ("; then
    echo "ERROR: no simulator device type named '$device'. This Xcode has:" >&2
    xcrun simctl list devicetypes | grep -E '^iPhone' >&2
    exit 1
  fi
done

# Simulators are created per pass and deleted on any exit: a fresh one has no
# token in its keychain, no index and the backup card still to show, which is
# what the tour expects. The result bundle records the test's environment,
# password included, so it never outlives the run.
CREATED=()
cleanup() {
  for udid in "${CREATED[@]+"${CREATED[@]}"}"; do
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid" >/dev/null 2>&1 || true
  done
  rm -rf "$WORK/results"
}
trap cleanup EXIT

mkdir -p "$WORK"
echo "==> $(xcodebuild -version | head -1) / iOS Simulator SDK $(xcrun --sdk iphonesimulator --show-sdk-version)"
echo "    server $SHOT_SERVER as $SHOT_USERNAME, library $SHOT_LIBRARY"
echo "    scenes $SHOT_SCENES"

# Signed ad hoc (identity "-"): an unsigned simulator app gets no entitlements,
# and without them the keychain refuses the token (-34018).
echo "[1/2] Building for testing..."
if ! xcodebuild build-for-testing \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$DD" \
    IPHONEOS_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
    CODE_SIGN_IDENTITY=- \
    CODE_SIGNING_ALLOWED=YES \
    > "$WORK/build.log" 2>&1; then
  grep -E "error:" "$WORK/build.log" | sort -u | head -40 >&2 || tail -40 "$WORK/build.log" >&2
  echo "ERROR: build failed, full log in $WORK/build.log" >&2
  exit 1
fi

check_images() {
  local dir=$1 found=0 bad=0 file size alpha
  for file in "$dir"/[0-9][0-9]-*.png; do
    [ -e "$file" ] || continue
    found=$((found + 1))
    size="$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixelWidth/ {w=$2} /pixelHeight/ {h=$2} END {print w "x" h}')"
    alpha="$(sips -g hasAlpha "$file" | awk '/hasAlpha/ {print $2}')"
    case " $ACCEPTED " in
      *" $size "*) ;;
      *) echo "    ERROR: $(basename "$file") is $size, not a size App Store Connect takes"; bad=1 ;;
    esac
    if [ "$alpha" != "no" ]; then
      echo "    ERROR: $(basename "$file") has an alpha channel"
      bad=1
    fi
  done
  if [ "$found" -ne "${#SCENES[@]}" ]; then
    echo "    ERROR: $found images for ${#SCENES[@]} scenes"
    bad=1
  fi
  return "$bad"
}

echo "[2/2] Taking screenshots..."
failed=0
for device in "${DEVICES[@]}"; do
  slug="$(echo "$device" | tr ' ' '-')"
  for appearance in "${APPEARANCES[@]}"; do
    dir="$SHOT_OUTPUT/$slug/$appearance"
    echo "--> $device, $appearance"
    rm -rf "$dir"
    mkdir -p "$dir"

    udid="$(xcrun simctl create "jellypic-$slug-$appearance" "$device")"
    CREATED+=("$udid")
    xcrun simctl boot "$udid"
    xcrun simctl bootstatus "$udid" -b >/dev/null
    xcrun simctl ui "$udid" appearance "$appearance"
    if [ -n "$SHOT_STATUS_BAR" ]; then
      xcrun simctl status_bar "$udid" override \
        --time "$SHOT_STATUS_BAR" \
        --dataNetwork wifi --wifiMode active --wifiBars 3 \
        --cellularMode active --cellularBars 4 \
        --batteryState discharging --batteryLevel 100
    fi
    # Only backup:automatic asks for photo access. Granted up front so no
    # system alert can land in a shot; the tour also answers it if it shows.
    xcrun simctl privacy "$udid" grant photos "$BUNDLE_ID" >/dev/null 2>&1 || true

    # xcodebuild hands TEST_RUNNER_<NAME> to the test process as <NAME>. Set
    # on this one command only, so the password is in no other environment.
    mkdir -p "$WORK/results"
    if TEST_RUNNER_SHOT_SERVER="$SHOT_SERVER" \
       TEST_RUNNER_SHOT_USERNAME="$SHOT_USERNAME" \
       TEST_RUNNER_SHOT_PASSWORD="$SHOT_PASSWORD" \
       TEST_RUNNER_SHOT_LIBRARY="$SHOT_LIBRARY" \
       TEST_RUNNER_SHOT_SCENES="$SHOT_SCENES" \
       TEST_RUNNER_SHOT_LOCALE="$SHOT_LOCALE" \
       TEST_RUNNER_SHOT_SETTLE="$SHOT_SETTLE" \
       TEST_RUNNER_SHOT_DIR="$dir" \
       xcodebuild test-without-building \
         -project "$PROJECT" \
         -scheme "$SCHEME" \
         -destination "id=$udid" \
         -derivedDataPath "$DD" \
         -resultBundlePath "$WORK/results/$slug-$appearance.xcresult" \
         > "$WORK/test-$slug-$appearance.log" 2>&1; then
      check_images "$dir" || failed=1
    else
      grep -E "error:|failed|Failing" "$WORK/test-$slug-$appearance.log" | grep -v "^Testing failed:$" | sort -u | head -20 || true
      echo "    ERROR: the tour failed; failure.png in $dir shows where"
      failed=1
    fi
    rm -rf "$WORK/results"

    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    ls -1 "$dir" | sed 's/^/    /'
  done
done

if [ "$failed" -ne 0 ]; then
  echo "==> Done with errors. Images in $SHOT_OUTPUT"
  exit 1
fi
echo "==> Done. Images in $SHOT_OUTPUT"
