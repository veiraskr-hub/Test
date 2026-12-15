#!/bin/bash
# OpenPocketCine + gimbal framing presets: personal build setup for macOS.
#
# Usage:  ./setup.sh [--free] [TEAM_ID] [bundle-id-prefix]
#   --free            free Apple ID (Personal Team): also apply the free-signing patches, which drop
#                     the Hotspot / Wi-Fi Information entitlements (Multiview on a Wi-Fi the device
#                     is already on; no direct single-camera connection)
#   TEAM_ID           optional: your Apple Developer Team ID (10 characters). Leave it out (or
#                     pass "-") to pick the team in Xcode > Signing & Capabilities instead.
#   bundle-id-prefix  optional, default com.personal.<mac user name>
#
# What it does:
#   1. Clones OpenPocketCine at the tested commit, plus its OpenCine library at the pinned commit
#   2. Applies the preset patches in ./patches
#   3. Swaps the original developer's team and bundle IDs for yours
#   4. Generates the Xcode project (xcodegen) and opens it
set -euo pipefail

OPC_COMMIT=8348c1cb91e1838e65ca0ee72199009c6f038b6a
OPC_REPO=https://github.com/erik-sutton95/OpenPocketCine.git
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HOME/OsmoPresetsBuild}

FREE=""
if [ "${1:-}" = "--free" ]; then FREE=1; shift; fi
TEAM=${1:-}
[ "$TEAM" = "-" ] && TEAM=""
USER_SLUG=$(id -un | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')
PREFIX=${2:-com.personal.${USER_SLUG:-me}}

command -v git >/dev/null || { echo "git이 필요합니다: xcode-select --install" >&2; exit 1; }
if ! command -v xcodegen >/dev/null && [ -z "${SKIP_XCODEGEN:-}" ]; then
  echo "xcodegen이 필요합니다: brew install xcodegen" >&2
  exit 1
fi

mkdir -p "$WORK"
cd "$WORK"
if [ ! -d OpenPocketCine/.git ]; then
  git clone -q "$OPC_REPO" OpenPocketCine
fi
cd OpenPocketCine
git fetch -q origin "$OPC_COMMIT" 2>/dev/null || true
git -c advice.detachedHead=false checkout -q "$OPC_COMMIT"
echo "OpenPocketCine $OPC_COMMIT"
sh scripts/checkout-opencine.sh

apply() { # repo-dir patch-file
  if git -C "$1" apply --reverse --check "$2" 2>/dev/null; then
    echo "이미 적용됨: $(basename "$2")"
  else
    git -C "$1" apply "$2"
    echo "적용: $(basename "$2")"
  fi
}
apply "$WORK/OpenCine" "$HERE/patches/OpenCine-gimbal-presets.patch"
apply "$WORK/OpenPocketCine" "$HERE/patches/OpenPocketCine-gimbal-presets.patch"
if [ -n "$FREE" ]; then
  apply "$WORK/OpenCine" "$HERE/patches/OpenCine-free-signing.patch"
  apply "$WORK/OpenPocketCine" "$HERE/patches/OpenPocketCine-free-signing.patch"
  echo "무료 계정 모드: iPad를 공유기 Wi-Fi에 설정 앱에서 먼저 연결한 뒤 Multiview를 쓰세요."
fi
# Multiview Record all: press each camera's own record path (the group path did nothing on 2x Pocket 3).
apply "$WORK/OpenCine" "$HERE/patches/OpenCine-record-all-fix.patch"

# Your team and bundle IDs instead of the original developer's.
perl -pi -e "s/DEVELOPMENT_TEAM: \"[A-Z0-9]*\"/DEVELOPMENT_TEAM: \"$TEAM\"/g; \
  s/com\.opencapture\.openpocketcine/$PREFIX.openpocketcine/g; \
  s/bundleIdPrefix: com\.opencapture/bundleIdPrefix: $PREFIX/" ios/project.yml
# The watch app names its iPhone app by bundle ID too.
perl -pi -e "s/com\.opencapture\.openpocketcine/$PREFIX.openpocketcine/g" ios/OpenPocketCineWatch/Info.plist
echo "팀: ${TEAM:-(Xcode에서 선택)}, 번들 ID: $PREFIX.openpocketcine"

if [ -n "${SKIP_XCODEGEN:-}" ]; then
  echo "SKIP_XCODEGEN: 프로젝트 생성 생략"
  exit 0
fi
cd ios
xcodegen generate
echo
if [ -z "$TEAM" ]; then
  echo "Xcode에서 OpenPocketCine 타깃과 OpenPocketCineWatch 타깃의 Signing & Capabilities > Team 을 본인 계정으로 고르세요."
fi
echo "완료. Xcode가 열리면 상단에서 OpenPocketCine 스킴과 연결된 iPhone/iPad를 고르고 ▶ 를 누르세요."
open OpenPocketCine.xcodeproj
