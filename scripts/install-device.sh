#!/usr/bin/env bash
# Build Mini Tube (Release) and install it on a connected iPhone/iPad — or on a simulator.
#
#   ./scripts/install-device.sh                 # auto: first paired iPhone + the Team Xcode knows
#   ./scripts/install-device.sh --list          # show devices and Teams, do nothing else
#   ./scripts/install-device.sh --device "iPhone" --team ABCDE12345
#   ./scripts/install-device.sh --build-only    # build + sign, don't install
#   ./scripts/install-device.sh --simulator     # run on the iPhone simulator instead
#
# Needs: Xcode (xcodebuild, devicectl), python3, and xcodegen (brew install xcodegen) to make the .xcodeproj.
# A free Apple ID works; the app then expires after 7 days — just run this script again.

set -euo pipefail
cd "$(dirname "$0")/.."

APP=MiniTube
SCHEME=MiniTube
BUNDLE_ID="${BUNDLE_ID:-com.local.minitube}"
TEAM="${TEAM_ID:-}"
DEVICE=""
MODE=device          # device | simulator
LIST=0 BUILD_ONLY=0 LAUNCH=1 CONFIG=Release
BUILD_DIR=".build"

red()  { printf '\033[31m%s\033[0m\n' "$*" >&2; }
bold() { printf '\033[1m%s\033[0m\n' "$*"; }
die()  { red "✗ $*"; exit 1; }

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list) LIST=1 ;;
    --device) DEVICE="${2:?--device needs a name or UDID}"; shift ;;
    --team) TEAM="${2:?--team needs a Team ID}"; shift ;;
    --bundle-id) BUNDLE_ID="${2:?--bundle-id needs a value}"; shift ;;
    --simulator) MODE=simulator ;;
    --build-only) BUILD_ONLY=1 ;;
    --no-launch) LAUNCH=0 ;;
    --debug) CONFIG=Debug ;;
    -h|--help) usage ;;
    *) die "unknown option: $1 (try --help)" ;;
  esac
  shift
done

command -v xcodebuild >/dev/null || die "Xcode command line tools not found (install Xcode)."
command -v python3    >/dev/null || die "python3 not found."
xcrun --find devicectl >/dev/null 2>&1 || die "devicectl not found: needs Xcode 15 or newer."

# --- project -----------------------------------------------------------------
if command -v xcodegen >/dev/null; then
  xcodegen generate --quiet >/dev/null
elif [[ ! -d "$APP.xcodeproj" ]]; then
  die "$APP.xcodeproj is missing and xcodegen is not installed:  brew install xcodegen"
fi

# --- discovery ---------------------------------------------------------------
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
xcrun devicectl list devices --json-output "$TMP/devices.json" >/dev/null 2>&1 || true

# prints: UDID<TAB>name<TAB>osVersion<TAB>developerMode   (paired physical iOS devices only)
physical_devices() {
  python3 - "$TMP/devices.json" <<'PY'
import json, sys
try: d = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: sys.exit(0)
for x in d:
    hw, dp, cp = x.get("hardwareProperties", {}), x.get("deviceProperties", {}), x.get("connectionProperties", {})
    if hw.get("reality") != "simulated" and hw.get("platform") == "iOS" and cp.get("pairingState") == "paired":   # some iPads report no "reality"
        print("\t".join([hw.get("udid", ""), dp.get("name", "?"), dp.get("osVersionNumber", "?"), str(dp.get("developerModeStatus"))]))
PY
}

# prints: teamID<TAB>teamName
xcode_teams() {
  defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c '
import plistlib, sys
try: d = plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
except Exception: sys.exit(0)
seen = set()
for teams in d.values():
    for t in teams:
        if t.get("teamID") and t["teamID"] not in seen:
            seen.add(t["teamID"]); print(t["teamID"] + "\t" + t.get("teamName", ""))
' || true
}

if [[ $LIST -eq 1 ]]; then
  bold "Devices (paired, physical):"
  physical_devices | awk -F'\t' '{printf "  %-26s %-28s iOS %-8s developer mode: %s\n", $1, $2, $3, $4}'
  [[ -n "$(physical_devices)" ]] || echo "  (none — connect with a cable, unlock it, tap Trust)"
  bold "Teams known to Xcode:"
  xcode_teams | awk -F'\t' '{printf "  %-12s %s\n", $1, $2}'
  [[ -n "$(xcode_teams)" ]] || echo "  (none — Xcode ▸ Settings ▸ Accounts ▸ add your Apple ID)"
  exit 0
fi

# --- simulator mode ----------------------------------------------------------
if [[ $MODE == simulator ]]; then
  SIM_NAME="${DEVICE:-iPhone 17 Pro}"
  bold "▶ Building for simulator “${SIM_NAME}”…"
  xcodebuild -project "$APP.xcodeproj" -scheme "$SCHEME" -configuration "$CONFIG" \
    -destination "platform=iOS Simulator,name=$SIM_NAME" -derivedDataPath "$BUILD_DIR" \
    CODE_SIGNING_ALLOWED=NO build >"$TMP/build.log" 2>&1 || { tail -25 "$TMP/build.log"; die "build failed"; }
  PRODUCT="$BUILD_DIR/Build/Products/$CONFIG-iphonesimulator/$APP.app"
  xcrun simctl boot "$SIM_NAME" 2>/dev/null || true
  open -a Simulator
  xcrun simctl bootstatus "$SIM_NAME" -b >/dev/null 2>&1 || true
  xcrun simctl install "$SIM_NAME" "$PRODUCT"
  [[ $LAUNCH -eq 1 ]] && xcrun simctl launch "$SIM_NAME" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PRODUCT/Info.plist")" >/dev/null
  bold "✓ Mini Tube is running on the simulator."
  exit 0
fi

# --- pick the device ---------------------------------------------------------
DEVICES="$(physical_devices)"
[[ -n "$DEVICES" ]] || die "No paired iPhone/iPad found. Plug it in, unlock it, tap “Trust”, then retry (see --list)."
if [[ -n "$DEVICE" ]]; then
  LINE="$(awk -F'\t' -v q="$DEVICE" 'tolower($1)==tolower(q) || tolower($2)==tolower(q)' <<<"$DEVICES" | head -1)"
  [[ -n "$LINE" ]] || die "device “${DEVICE}” not found. Available:"$'\n'"$(awk -F'\t' '{print "   " $2 "  (" $1 ")"}' <<<"$DEVICES")"
else
  COUNT="$(wc -l <<<"$DEVICES" | tr -d ' ')"
  if [[ $COUNT -gt 1 ]]; then
    if [[ -t 0 ]]; then
      bold "Several devices — pick one:"
      i=1; while IFS=$'\t' read -r u n v _; do echo "  $i) $n  (iOS $v)"; i=$((i+1)); done <<<"$DEVICES"
      read -rp "Number: " pick
      LINE="$(sed -n "${pick}p" <<<"$DEVICES")"; [[ -n "$LINE" ]] || die "invalid choice"
    else
      die "several devices connected; pass --device NAME_OR_UDID (see --list)"
    fi
  else
    LINE="$DEVICES"
  fi
fi
UDID="$(cut -f1 <<<"$LINE")"; DNAME="$(cut -f2 <<<"$LINE")"; DOS="$(cut -f3 <<<"$LINE")"; DDEV="$(cut -f4 <<<"$LINE")"
[[ "$DDEV" == "enabled" || "$DDEV" == "None" ]] || red "! Developer Mode looks off on “${DNAME}”: Settings ▸ Privacy & Security ▸ Developer Mode (restarts the phone)."
bold "▶ Device: $DNAME (iOS $DOS)"
BUILD_DIR=".build/$UDID"      # one build folder per device: assets are thinned per device, so sharing one breaks the signature

# --- pick the team -----------------------------------------------------------
if [[ -z "$TEAM" ]]; then
  TEAMS="$(xcode_teams || true)"
  [[ -n "$TEAMS" ]] || die "No Apple Team found. Add your Apple ID in Xcode ▸ Settings ▸ Accounts, or pass --team ID."
  if [[ $(wc -l <<<"$TEAMS" | tr -d ' ') -gt 1 ]]; then
    [[ -t 0 ]] || die "several Teams; pass --team ID (see --list)"
    bold "Several Teams — pick one:"
    i=1; while IFS=$'\t' read -r id name; do echo "  $i) $name ($id)"; i=$((i+1)); done <<<"$TEAMS"
    read -rp "Number: " pick; TEAM="$(sed -n "${pick}p" <<<"$TEAMS" | cut -f1)"; [[ -n "$TEAM" ]] || die "invalid choice"
  else
    TEAM="$(cut -f1 <<<"$TEAMS")"
  fi
fi
bold "▶ Team: $TEAM · bundle id: $BUNDLE_ID · $CONFIG"

# --- build + sign ------------------------------------------------------------
bold "▶ Building (first run takes a minute)…"
if ! xcodebuild -project "$APP.xcodeproj" -scheme "$SCHEME" -configuration "$CONFIG" \
      -destination "id=$UDID" -derivedDataPath "$BUILD_DIR" -allowProvisioningUpdates \
      DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
      build >"$TMP/build.log" 2>&1; then
  grep -E "error:|warning: .*(provision|sign)" "$TMP/build.log" | sort -u | head -12 >&2 || tail -25 "$TMP/build.log" >&2
  red ""
  red "Common fixes:"
  red "  • “bundle identifier is not available” → use your own:  BUNDLE_ID=com.yourname.minitube $0"
  red "  • “No account / no signing certificate” → Xcode ▸ Settings ▸ Accounts, sign in, then retry"
  red "  • Free accounts allow only a few app IDs per week — wait or reuse the same bundle id"
  die "build failed (full log: $BUILD_DIR/last-build.log)"
fi
mkdir -p "$BUILD_DIR"; cp "$TMP/build.log" "$BUILD_DIR/last-build.log"
PRODUCT="$BUILD_DIR/Build/Products/$CONFIG-iphoneos/$APP.app"
[[ -d "$PRODUCT" ]] || die "build finished but $PRODUCT is missing"
codesign --verify --strict "$PRODUCT" 2>/dev/null || die "signature check failed for $PRODUCT"
bold "✓ Built and signed: $PRODUCT"
[[ $BUILD_ONLY -eq 1 ]] && exit 0

# --- install + launch ---------------------------------------------------------
bold "▶ Installing on “${DNAME}”… (keep the phone unlocked)"
xcrun devicectl device install app --device "$UDID" "$PRODUCT" >"$TMP/install.log" 2>&1 \
  || { tail -15 "$TMP/install.log" >&2; die "install failed — is the phone unlocked and trusted?"; }
bold "✓ Installed."

if [[ $LAUNCH -eq 1 ]]; then
  if xcrun devicectl device process launch --device "$UDID" --terminate-existing "$BUNDLE_ID" >"$TMP/launch.log" 2>&1; then
    bold "✓ Launched."
  else
    cat <<EOF
! Installed, but the phone refused to open it yet. First time only, on the phone:
    Settings ▸ General ▸ VPN & Device Management ▸ (your Apple ID) ▸ Trust
  then tap the Mini Tube icon.
EOF
  fi
fi
echo "Free Apple ID: the app stops opening after 7 days — run this script again to renew it."
