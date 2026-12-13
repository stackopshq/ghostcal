#!/usr/bin/env bash
# Construit l'application iOS native et déroule ses tests sur un simulateur.
#
#   tools/ios/run-ios-tests.sh            cœur, projet, compilation, tests
#   SKIP_CORE=1 tools/ios/run-ios-tests.sh   sans reconstruire le cœur Rust
#
# Les rapports (xcresult) vont dans apps/ios/TestResults : un échec en CI ne laisse
# sinon qu'un nom de test.
set -euo pipefail

PRODUIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS="$PRODUIT/apps/ios"

# One build at a time on the shared Mac (GhostPass, Le Terrier, Domokit): the lock is
# held from here to the end of the script, the core's cargo build included.
# shellcheck source=mac-lock.sh
. "$PRODUIT/tools/ios/mac-lock.sh"

if [[ "${SKIP_CORE:-}" != "1" ]]; then
  "$PRODUIT/tools/ios/build-xcframework.sh"
fi

cd "$IOS"
xcodegen generate --quiet

# Le plus récent des iPhone disponibles : le nom exact change à chaque Xcode, et un nom
# figé fait échouer le job le jour d'une mise à jour du Mac.
SIMULATEUR="$(xcrun simctl list devices available -j |
  python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"]
noms=[x["name"] for k,v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone")]
print(sorted(noms)[-1] if noms else "")')"
if [[ -z "$SIMULATEUR" ]]; then
  echo "Aucun simulateur iPhone disponible sur ce Mac." >&2
  exit 1
fi
echo "Simulateur : $SIMULATEUR"

rm -rf TestResults
mkdir -p TestResults
statut=0
# Les captures de CapturesTests : la variable passe au test par le préfixe TEST_RUNNER_.
export TEST_RUNNER_GHOSTCAL_CAPTURES="$IOS/TestResults/captures"
xcodebuild test \
  -project Ghostcal.xcodeproj \
  -scheme Ghostcal \
  -destination "platform=iOS Simulator,name=$SIMULATEUR" \
  -resultBundlePath TestResults/Ghostcal.xcresult \
  -derivedDataPath .build/DerivedData \
  `# Signature ad hoc (« Sign to Run Locally ») : sans aucune signature, le simulateur` \
  `# refuse de lancer une application qui embarque une extension et des droits.` \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  >TestResults/xcodebuild.log 2>&1 || statut=$?
# Le journal complet est long : n'en montrer que les erreurs et le bilan des tests.
grep -E "error:|warning: .*/Ghostcal/|Test Suite .*(passed|failed)|Executed|\*\* " \
  TestResults/xcodebuild.log | tail -150 || true
exit "$statut"
