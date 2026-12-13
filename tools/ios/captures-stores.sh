#!/usr/bin/env bash
# Les captures des boutiques de l'application iOS : le schéma Vitrine (UITests/VitrineTests.swift)
# sur un iPhone 6,9 pouces et un iPad 13 pouces, en français et en anglais.
#
#   tools/ios/captures-stores.sh        # dans apps/ios/Vitrine/<appareil>/<langue>/
#
# En JPEG : App Store Connect refuse les PNG à couche alpha. SKIP_CORE=1 saute le cœur Rust
# s'il est déjà construit.
set -euo pipefail
PRODUIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS="$PRODUIT/apps/ios"
. "$PRODUIT/tools/ios/mac-lock.sh"
if [[ "${SKIP_CORE:-}" != "1" ]]; then
  "$PRODUIT/tools/ios/build-xcframework.sh"
fi
cd "$IOS"
xcodegen generate --quiet

# Le plus récent simulateur dont le nom commence ainsi.
simulateur() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
prefixe = sys.argv[1]
d = json.load(sys.stdin)["devices"]
noms = sorted({x["name"] for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith(prefixe)})
print(noms[-1] if noms else "")' "$1"
}

rm -rf Vitrine
for appareil in iphone ipad; do
  case "$appareil" in
    iphone) nom="$(simulateur "iPhone 17 Pro Max")"; [[ -n "$nom" ]] || nom="$(simulateur "iPhone 16 Pro Max")" ;;
    ipad) nom="$(simulateur "iPad Pro 13")" ;;
  esac
  if [[ -z "$nom" ]]; then
    echo "Pas de simulateur pour $appareil sur ce Mac." >&2
    exit 1
  fi
  echo "== $appareil : $nom"
  sortie="$IOS/Vitrine/$appareil"
  mkdir -p "$sortie"
  TEST_RUNNER_GHOSTCAL_VITRINE="$sortie" xcodebuild test \
    -project Ghostcal.xcodeproj \
    -scheme Vitrine \
    -destination "platform=iOS Simulator,name=$nom" \
    -derivedDataPath .build/DerivedData \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
    >"$sortie/xcodebuild.log" 2>&1 || {
      grep -E "error:|failed|Executed" "$sortie/xcodebuild.log" | tail -40
      exit 1
    }
  for png in "$sortie"/*/*.png; do
    sips -s format jpeg -s formatOptions 92 "$png" --out "${png%.png}.jpg" >/dev/null
    rm "$png"
  done
  for jpg in "$sortie"/fr/*.jpg; do
    echo "   $(basename "$jpg") $(sips -g pixelWidth -g pixelHeight "$jpg" | awk '/pixel/{printf "%s ", $2}')"
  done
done
