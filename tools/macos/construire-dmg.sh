#!/usr/bin/env bash
# GhostCal pour macOS, de bout en bout sur le runner Mac : construire, signer en Developer ID,
# notariser, agrafer, mettre en image disque. Ce que docs/macos.md décrit à la main (étapes 3
# à 6), dans le même ordre : l'application est notarisée et agrafée AVANT d'être mise dans
# l'image, puis l'image est signée, notarisée et agrafée à son tour.
#
#   tools/macos/construire-dmg.sh      # → apps/mobile/build/dmg/GhostCal-<version>.dmg (+ .sha256)
#
# Variables (CI, protégées et masquées) :
#   MACOS_DEVID_P12_B64       le certificat « Developer ID Application » et sa clé, en .p12, en base64
#   MACOS_DEVID_P12_PASSWORD  le mot de passe du .p12
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_B64 (ou ASC_KEY / ASC_KEY_PATH)
#                             la clé App Store Connect, pour la notarisation et les profils
# Le certificat va dans un trousseau temporaire, propre au job et supprimé à la fin : rien ne
# reste dans le trousseau du compte du runner.
set -euo pipefail
PRODUIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MOBILE="$PRODUIT/apps/mobile"
EQUIPE=9WHCJ5W7S6
. "$PRODUIT/tools/ios/mac-lock.sh"
. "$PRODUIT/tools/ios/asc-key.sh"
for nom in MACOS_DEVID_P12_B64 MACOS_DEVID_P12_PASSWORD; do
  [ -n "${!nom:-}" ] || { echo "$nom manque : rien n'est construit." >&2; exit 1; }
done

pubspec="$(sed -n 's/^version: *//p' "$MOBILE/pubspec.yaml")"
VERSION="${pubspec%%+*}"
echo "== GhostCal $pubspec pour macOS"

# ─── Le trousseau du job ───
TROUSSEAU="$(mktemp -d)/ghostcal-ci.keychain-db"
MDP_TROUSSEAU="$(uuidgen)"
P12="$(mktemp -t devid-XXXXXXXX).p12"
anciens="$(security list-keychains -d user | tr -d '"' | xargs)"
nettoyer() {
  security list-keychains -d user -s $anciens >/dev/null 2>&1 || true
  security delete-keychain "$TROUSSEAU" >/dev/null 2>&1 || true
  rm -f "$P12"
  [ -n "${CLEAN_KEY:-}" ] && rm -f "$CLEAN_KEY"
  rm -rf "$IOS_RUNNER_LOCK"
}
# Ce piège remplace ceux de mac-lock.sh et d'asc-key.sh : il fait aussi leur part.
trap nettoyer EXIT INT TERM
security create-keychain -p "$MDP_TROUSSEAU" "$TROUSSEAU"
security set-keychain-settings -lut 7200 "$TROUSSEAU"
security unlock-keychain -p "$MDP_TROUSSEAU" "$TROUSSEAU"
printf '%s' "$MACOS_DEVID_P12_B64" | base64 --decode >"$P12"
security import "$P12" -k "$TROUSSEAU" -P "$MACOS_DEVID_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$MDP_TROUSSEAU" "$TROUSSEAU" >/dev/null
security list-keychains -d user -s "$TROUSSEAU" $anciens
IDENTITE="$(security find-identity -v -p codesigning "$TROUSSEAU" | sed -n "s/.*\"\(Developer ID Application: .*($EQUIPE)\)\"/\1/p" | head -1)"
[ -n "$IDENTITE" ] || { echo "pas de « Developer ID Application » de l'équipe $EQUIPE dans le .p12" >&2; exit 1; }
echo "   identité : $IDENTITE, expire le $(security find-certificate -c "$IDENTITE" -p "$TROUSSEAU" | openssl x509 -noout -enddate | cut -d= -f2)"

notariser() {
  xcrun notarytool submit "$1" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
    --wait --output-format json >"$1.notarisation.json" || true
  statut="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$1.notarisation.json")"
  echo "   notarisation de $(basename "$1") : $statut"
  if [ "$statut" != Accepted ]; then
    id="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$1.notarisation.json")"
    [ -n "$id" ] && xcrun notarytool log "$id" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" || true
    exit 1
  fi
}

# ─── 3 · Construire, archiver, exporter en Developer ID ───
cd "$MOBILE"
rm -rf build/macos-ci build/dmg
flutter pub get >/dev/null
# --config-only : flutter écrit la configuration (Flutter-Generated.xcconfig,
# version, Pods) sans construire ni signer.
flutter build macos --release --config-only
# Signée en Developer ID dès l'archive, avec le profil Developer ID : le droit
# keychain-access-groups en exige un, même pour une signature ad hoc, et la Release
# du projet signe en Apple Development, dont le Mac de CI n'a pas la clé. Le profil
# est trouvé, ou créé, dans le compte par la clé d'API (tools/macos/profil_devid.py),
# lié au certificat importé plus haut et à lui seul.
SERIE="$(security find-certificate -c "$IDENTITE" -p "$TROUSSEAU" | openssl x509 -noout -serial)"
PROFIL_FICHIER="$(mktemp -d)/ghostcal-devid.provisionprofile"
IFS=$'\t' read -r PROFIL_NOM PROFIL_UUID < <(python3 "$PRODUIT/tools/macos/profil_devid.py" "$SERIE" "$PROFIL_FICHIER")
[ -n "$PROFIL_UUID" ] || { echo "pas de profil Developer ID" >&2; exit 1; }
for dossier in "$HOME/Library/MobileDevice/Provisioning Profiles" \
  "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"; do
  mkdir -p "$dossier"
  cp "$PROFIL_FICHIER" "$dossier/$PROFIL_UUID.provisionprofile"
done
echo "profil : $PROFIL_NOM ($PROFIL_UUID)"
# PROVISIONING_PROFILE_SPECIFIER n'est pas passé ici : il s'appliquerait aussi aux
# cadriciels (Sparkle), qui refusent un profil. La cible Runner le lit dans
# GHOSTCAL_PROFIL_DEVID (project.pbxproj, Release), vide hors CI.
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=macOS' -archivePath build/macos-ci/GhostCal.xcarchive \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" \
  DEVELOPMENT_TEAM="$EQUIPE" GHOSTCAL_PROFIL_DEVID="$PROFIL_NOM" \
  OTHER_CODE_SIGN_FLAGS="--keychain $TROUSSEAU" archive -quiet
# L'exportation re-signe avec le même certificat et le même profil, nommés.
cat >build/macos-ci/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>developer-id</string>
	<key>teamID</key><string>$EQUIPE</string>
	<key>signingStyle</key><string>manual</string>
	<key>signingCertificate</key><string>Developer ID Application</string>
	<key>provisioningProfiles</key>
	<dict><key>ch.stackops.ghostcal</key><string>$PROFIL_NOM</string></dict>
	<key>destination</key><string>export</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath build/macos-ci/GhostCal.xcarchive \
  -exportOptionsPlist build/macos-ci/ExportOptions.plist -exportPath build/macos-ci/export
APP=build/macos-ci/export/GhostCal.app
if codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert xml1 -o - - | grep -q get-task-allow; then
  echo "le paquet porte get-task-allow : la notarisation le refuserait" >&2; exit 1
fi
# Lu une fois dans une variable : sous pipefail, « codesign | grep -q » échoue quand grep
# s'arrête au premier résultat et que codesign écrit encore (SIGPIPE).
SIGNATURE="$(codesign -dvvv "$APP" 2>&1)"
grep -q "Authority=Developer ID Application: .*($EQUIPE)" <<<"$SIGNATURE" || {
  echo "le paquet n'est pas signé en Developer ID de l'équipe $EQUIPE :" >&2
  grep -E "^(Authority|TeamIdentifier|Identifier)=" <<<"$SIGNATURE" >&2 || true
  exit 1
}
grep -q "flags=.*runtime" <<<"$SIGNATURE" || { echo "pas de runtime durci" >&2; exit 1; }

# ─── 6, dans le bon ordre · l'application seule, notarisée puis agrafée ───
ditto -c -k --keepParent "$APP" build/macos-ci/GhostCal-app.zip
notariser build/macos-ci/GhostCal-app.zip
xcrun stapler staple "$APP"

# ─── 4 · L'image, autour de l'application agrafée ───
DMG="build/dmg/GhostCal-$VERSION.dmg"
mkdir -p build/macos-ci/image build/dmg
cp -R "$APP" build/macos-ci/image/
ln -s /Applications build/macos-ci/image/Applications
hdiutil create -volname GhostCal -srcfolder build/macos-ci/image -ov -format UDZO "$DMG" >/dev/null
codesign --sign "$IDENTITE" --keychain "$TROUSSEAU" --timestamp "$DMG"

# ─── 5 et 6 · L'image notarisée, agrafée, puis tout contrôlé ───
notariser "$DMG"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -vvv -t install "$DMG"
PT="$(hdiutil attach -nobrowse -readonly "$DMG" | grep -oE '/Volumes/.*')"
xcrun stapler validate "$PT/GhostCal.app"
spctl -a -vvv -t exec "$PT/GhostCal.app"
hdiutil detach -force "$PT" >/dev/null
(cd build/dmg && shasum -a 256 "GhostCal-$VERSION.dmg" >"GhostCal-$VERSION.dmg.sha256")
echo "== $DMG : $(stat -f %z "$DMG") octets, $(cut -d' ' -f1 "$DMG.sha256")"
