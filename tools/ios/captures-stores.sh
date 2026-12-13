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

# Un simulateur à soi pour chaque appareil, créé au besoin depuis le modèle d'Xcode le plus
# récent dont le nom suit le motif (« iPhone 17 Pro Max », « iPad Pro 13-inch (M5) ») et le
# plus récent iOS : les noms des simulateurs livrés changent à chaque version d'Xcode. Le
# modèle le plus récent est celui au plus grand numéro, pas le dernier de la liste (un
# « iPhone 11 Pro Max » y vient après, et ses captures 1242 x 2688 ne vont pas en 6,9 pouces).
# Le nom du simulateur porte celui du modèle : un simulateur d'un autre modèle n'est pas repris.
simulateur() {
  python3 - "$1" "$2" <<'PY'
import json, re, subprocess, sys
prefixe, motif = sys.argv[1], re.compile(sys.argv[2])
def lire(*a):
    return json.loads(subprocess.run(["xcrun", "simctl", "list", *a, "-j"], capture_output=True, check=True).stdout)
def rang(nom):
    return [int(n) for n in re.findall(r"\d+", nom)]
types = sorted((t for t in lire("devicetypes")["devicetypes"] if motif.search(t["name"])),
               key=lambda t: rang(t["name"]))
runtimes = [r for r in lire("runtimes", "available")["runtimes"] if r["platform"] == "iOS"]
if not types or not runtimes:
    sys.exit(f"ni modèle « {motif.pattern} » ni iOS sur ce Mac")
type_ = types[-1]
nom = f"{prefixe} {type_['name']}"
for liste in lire("devices", "available")["devices"].values():
    for d in liste:
        if d["name"] == nom:
            print(d["udid"]); sys.exit()
runtime = sorted(runtimes, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
sys.stderr.write(f"création de « {nom} » : iOS {runtime['version']}\n")
print(subprocess.run(["xcrun", "simctl", "create", nom, type_["identifier"], runtime["identifier"]],
                     capture_output=True, text=True, check=True).stdout.strip())
PY
}

rm -rf Vitrine
for appareil in iphone ipad; do
  case "$appareil" in
    iphone) udid="$(simulateur Vitrine '^iPhone \d+ Pro Max$')" taille="1320 2868" ;;
    ipad) udid="$(simulateur Vitrine '^iPad Pro 13')" taille="2064 2752" ;;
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
  # La taille qu'attend l'emplacement d'App Store Connect (iPhone 6,9 pouces, iPad 13 pouces),
  # vérifiée ici : une autre taille n'y est refusée qu'à la demande de revue (SPEC_MISMATCH).
  for jpg in "$sortie"/*/*.jpg; do
    lue="$(sips -g pixelWidth -g pixelHeight "$jpg" | awk '/pixel/{print $2}' | xargs)"
    if [[ "$lue" != "$taille" ]]; then
      echo "$jpg : $lue au lieu de $taille" >&2
      exit 1
    fi
  done
  echo "   $(find "$sortie" -name '*.jpg' | wc -l | xargs) captures en ${taille/ / x }"
done
