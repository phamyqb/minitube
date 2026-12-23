#!/usr/bin/env bash
# Build Mini Tube for Android and install it on a connected phone/tablet — or on an emulator.
#
#   ./scripts/install-android.sh                  # release build, install on the only connected device
#   ./scripts/install-android.sh --debug          # debug build (faster, not minified)
#   ./scripts/install-android.sh --list           # show devices and emulators, do nothing else
#   ./scripts/install-android.sh --device SERIAL  # pick a device when several are connected
#   ./scripts/install-android.sh --emulator Pixel_7   # boot that emulator (if needed) and install there
#   ./scripts/install-android.sh --app-id com.ban.minitube   # different package name (install side by side)
#   ./scripts/install-android.sh --build-only     # build the APK, don't install
#
# Needs: JDK 17+ and the Android SDK (Android Studio installs both). The phone needs
# Developer options → USB debugging turned on. The APK ends up in app/build/outputs/apk/.

set -euo pipefail
cd "$(dirname "$0")/.."

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
ADB="$SDK/platform-tools/adb"
EMU="$SDK/emulator/emulator"
VARIANT=release DEVICE="" AVD="" APP_ID="" LIST=0 BUILD_ONLY=0

red()  { printf '\033[31m%s\033[0m\n' "$*" >&2; }
bold() { printf '\033[1m%s\033[0m\n' "$*"; }
die()  { red "✗ $*"; exit 1; }
usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) VARIANT=debug ;;
    --release) VARIANT=release ;;
    --list) LIST=1 ;;
    --device) DEVICE="${2:?}"; shift ;;
    --emulator) AVD="${2:?}"; shift ;;
    --app-id) APP_ID="${2:?}"; shift ;;
    --build-only) BUILD_ONLY=1 ;;
    -h|--help) usage ;;
    *) die "Unknown option: $1 (see --help)" ;;
  esac
  shift
done

[[ -x "$ADB" ]] || die "adb not found in $SDK — install Android Studio or set ANDROID_HOME"

if [[ -z "${JAVA_HOME:-}" ]] && ! command -v java >/dev/null; then
  STUDIO_JBR="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
  [[ -d "$STUDIO_JBR" ]] && export JAVA_HOME="$STUDIO_JBR" || die "No JDK found — install JDK 17+ or Android Studio"
fi

if [[ $LIST == 1 ]]; then
  bold "Connected devices:"; "$ADB" devices -l | tail -n +2
  bold "Emulators:"; [[ -x "$EMU" ]] && "$EMU" -list-avds || echo "(emulator not installed)"
  exit 0
fi

# ---- build
[[ $VARIANT == debug ]] && TASK=assembleDebug || TASK=assembleRelease
ARGS=(":app:$TASK")
[[ -n "$APP_ID" ]] && ARGS+=("-PappId=$APP_ID")
bold "▶ Building ($VARIANT${APP_ID:+, $APP_ID})…"
./gradlew "${ARGS[@]}" -q
APK="app/build/outputs/apk/$VARIANT/app-$VARIANT.apk"
[[ -f "$APK" ]] || die "Build finished but $APK is missing"
bold "✓ $APK ($(du -h "$APK" | cut -f1))"
[[ $BUILD_ONLY == 1 ]] && exit 0

# ---- pick a device
if [[ -n "$AVD" ]]; then
  [[ -x "$EMU" ]] || die "Android emulator is not installed"
  if ! "$ADB" devices | grep -q '^emulator-'; then
    bold "▶ Booting emulator ${AVD}…"
    nohup "$EMU" -avd "$AVD" -no-snapshot-save >/dev/null 2>&1 &
  fi
  "$ADB" wait-for-device
  until [[ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do sleep 2; done
  DEVICE="$("$ADB" devices | awk '/^emulator-/{print $1; exit}')"
fi
if [[ -z "$DEVICE" ]]; then
  DEVICES="$("$ADB" devices | awk 'NR>1 && $2=="device"{print $1}')"
  COUNT=$(printf '%s' "$DEVICES" | grep -c . || true)
  [[ $COUNT -eq 0 ]] && die "No device connected. Plug in a phone with USB debugging on, or use --emulator NAME (see --list)."
  [[ $COUNT -gt 1 ]] && die "Several devices connected ($(echo $DEVICES)) — pick one with --device SERIAL"
  DEVICE="$DEVICES"
fi

# ---- install + launch
PKG="${APP_ID:-com.local.minitube}"
bold "▶ Installing on ${DEVICE}…"
if ! "$ADB" -s "$DEVICE" install -r "$APK"; then
  red "Install failed. If an older build signed with a different key is installed, remove it first:"
  red "  $ADB -s $DEVICE uninstall $PKG"
  exit 1
fi
"$ADB" -s "$DEVICE" shell am start -n "$PKG/com.local.minitube.ui.MainActivity" >/dev/null
bold "✓ Mini Tube is running on $DEVICE"
