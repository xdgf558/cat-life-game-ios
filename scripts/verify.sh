#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CACHE_VOLUME="${CATLIFE_CACHE_VOLUME:-/Volumes/AI作品素材}"
CACHE_ROOT="${CATLIFE_CACHE_ROOT:-$CACHE_VOLUME/开发缓存/本机编译缓存/cat-life-game-ios/local}"

MODE="core"
SIM_UDID=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --core) MODE="core"; shift ;;
    --app-tests) MODE="app-tests"; SIM_UDID="${2:-}"; shift 2 ;;
    --sim-build) MODE="sim-build"; shift ;;
    *) echo "Usage: $0 [--core | --sim-build | --app-tests <SIM_UDID>]" >&2; exit 2 ;;
  esac
done

# 1. Fast static repo rule & script tests (no external volume required)
python3 -B "$ROOT/scripts/check_repo_rules.py" --root "$ROOT"
python3 -B -m unittest discover -s "$ROOT/scripts" -p "test_*.py" -q

# 2. Enforce external compile cache mount before any Swift/Xcode build (never silently fallback to /tmp)
if [[ -z "${CI:-}" ]]; then
  if ! mount | grep -Fq " on ${CACHE_VOLUME} ("; then
    echo "External cache volume is not mounted at ${CACHE_VOLUME}; aborting without falling back to /tmp." >&2
    exit 1
  fi
fi

mkdir -p "$CACHE_ROOT/ModuleCache.noindex" "$CACHE_ROOT/Core" "$CACHE_ROOT/DerivedData"

CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
SWIFT_MODULECACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_ROOT/ModuleCache.noindex" \
swift test --package-path "$ROOT/CatGameCore" --scratch-path "$CACHE_ROOT/Core" --jobs 4

if [[ "$MODE" == "sim-build" ]]; then
  python3 -B "$ROOT/scripts/check_runtime_assets.py" --root "$ROOT"
  xcodebuild build -project "$ROOT/CatLife.xcodeproj" -scheme CatLife \
    -configuration Debug -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$CACHE_ROOT/DerivedData" -jobs 4 \
    CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
    SWIFT_MODULE_CACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
    CODE_SIGNING_ALLOWED=NO
elif [[ "$MODE" == "app-tests" ]]; then
  if [[ -z "$SIM_UDID" ]]; then
    echo "--app-tests requires a simulator UDID" >&2
    exit 2
  fi
  python3 -B "$ROOT/scripts/check_runtime_assets.py" --root "$ROOT"
  xcodebuild test -project "$ROOT/CatLife.xcodeproj" -scheme CatLife \
    -configuration Debug -destination "platform=iOS Simulator,id=${SIM_UDID}" \
    -derivedDataPath "$CACHE_ROOT/DerivedData" -jobs 4 \
    -parallel-testing-enabled NO -only-testing:CatLifeTests \
    CLANG_MODULE_CACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
    SWIFT_MODULE_CACHE_PATH="$CACHE_ROOT/ModuleCache.noindex" \
    CODE_SIGNING_ALLOWED=NO
fi
