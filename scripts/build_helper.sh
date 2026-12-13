#!/bin/bash
# Compiles the phone-side reply helper (PhoneHelper/) into a small dex jar.
# Usage: build_helper.sh <output.jar>. Needs a JDK and the Android SDK (platform + build-tools).
# Exits 2 when the tools are missing, so the app can still be built without replies.
set -euo pipefail
OUT="$1"
cd "$(dirname "$0")/.."

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
PLATFORM="$(ls -d "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -1 || true)"
D8="$(ls -d "$SDK"/build-tools/*/d8 2>/dev/null | sort -V | tail -1 || true)"
if [[ -z "$PLATFORM" || -z "$D8" ]] || ! javac -version >/dev/null 2>&1; then exit 2; fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
javac --release 11 -nowarn -Xlint:-options -cp "$PLATFORM" -d "$WORK/classes" PhoneHelper/ReplyHelper.java
(cd "$WORK/classes" && find . -name '*.class' -print0 | xargs -0 "$D8" --release --min-api 26 --lib "$PLATFORM" --output "$WORK/helper.jar")
cp "$WORK/helper.jar" "$OUT"
