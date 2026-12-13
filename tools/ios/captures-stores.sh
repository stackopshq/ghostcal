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

# Un simulateur à soi pour chaque appareil, créé au besoin depuis le plus récent modèle
# d'Xcode dont le nom contient le motif (« Pro Max », « iPad Pro 13 ») et le plus récent
# iOS : les noms des simulateurs livrés changent à chaque version d'Xcode.
simulateur() {
  python3 - "$1" "$2" <<'PY'
import json, subprocess, sys
nom, motif = sys.argv[1], sys.argv[2]
def lire(*a):
    return json.loads(subprocess.run(["xcrun", "simctl", "list", *a, "-j"], capture_output=True, check=True).stdout)
for liste in lire("devices", "available")["devices"].values():
    for d in liste:
        if d["name"] == nom:
            print(d["udid"]); sys.exit()
types = [t for t in lire("devicetypes")["devicetypes"] if motif in t["name"]]
runtimes = [r for r in lire("runtimes", "available")["runtimes"] if r["platform"] == "iOS"]
if not types or not runtimes:
    sys.exit(f"ni modèle « {motif} » ni iOS sur ce Mac")
type_ = types[-1]
runtime = sorted(runtimes, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
sys.stderr.write(f"création de « {nom} » : {type_['name']}, iOS {runtime['version']}\n")
print(subprocess.run(["xcrun", "simctl", "create", nom, type_["identifier"], runtime["identifier"]],
                     capture_output=True, text=True, check=True).stdout.strip())
PY
}

rm -rf Vitrine
for appareil in iphone ipad; do
  case "$appareil" in
    iphone) udid="$(simulateur "Vitrine iPhone" "Pro Max")" ;;
    ipad) udid="$(simulateur "Vitrine iPad" "iPad Pro 13")" ;;
  esac
  echo "== $appareil : $udid"
  sortie="$IOS/Vitrine/$appareil"
  mkdir -p "$sortie"
  TEST_RUNNER_GHOSTCAL_VITRINE="$sortie" xcodebuild test \
    -project Ghostcal.xcodeproj \
    -scheme Vitrine \
    -destination "platform=iOS Simulator,id=$udid" \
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
