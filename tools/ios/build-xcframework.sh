#!/usr/bin/env bash
# Construit le cœur commun de la suite (`ghost-crypto-ffi`, UniFFI) pour l'application
# iOS native : une XCFramework statique et ses liaisons Swift.
#
# Le même binding que GhostPass : un seul cœur pour tous les produits (ghostsuite,
# ADR 0001). Il expose déjà tout ce que ghostcal emploie : `deriverCle`,
# `dechiffrerSymetrique`, `scellerVers`, `ouvrirSceau`.
#
# Sur un poste : le dépôt ghostsuite cloné à côté de celui-ci, ou GHOSTSUITE=… .
set -euo pipefail

CRATE=ghost-crypto-ffi
LIB=libghost_crypto_ffi.a
PRODUIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="${GHOSTSUITE:-$(cd "$PRODUIT/.." && pwd)/ghostsuite}"
if [[ ! -d "$ROOT/crates/$CRATE" ]]; then
  echo "Cœur commun introuvable : $ROOT/crates/$CRATE" >&2
  echo "Clonez git@gitlab.com:stackopsplatform/products/ghostsuite/ghostsuite.git à côté de ce dépôt," >&2
  echo "ou indiquez son chemin :  GHOSTSUITE=/chemin/vers/ghostsuite $0" >&2
  exit 1
fi
OUT="$PRODUIT/apps/ios"
BUILD="$ROOT/target"

cd "$ROOT"
for target in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios; do
  rustup target add "$target" >/dev/null
  # `--lib` seulement : `uniffi-bindgen` est un outil d'hôte.
  cargo build --release --lib -p "$CRATE" --target "$target"
done

SIM="$BUILD/ios-simulator"
mkdir -p "$SIM"
lipo -create \
  "$BUILD/aarch64-apple-ios-sim/release/$LIB" \
  "$BUILD/x86_64-apple-ios/release/$LIB" \
  -output "$SIM/$LIB"

rm -rf "$OUT/Generated" "$OUT/Headers" "$OUT/GhostcalCrypto.xcframework"
mkdir -p "$OUT/Generated" "$OUT/Headers"

cargo run --release --bin uniffi-bindgen -- generate \
  --library "$BUILD/aarch64-apple-ios/release/$LIB" \
  --language swift \
  --out-dir "$OUT/Generated"

mv "$OUT/Generated"/*.h "$OUT/Headers/"
mv "$OUT/Generated"/*.modulemap "$OUT/Headers/module.modulemap"

xcodebuild -create-xcframework \
  -library "$BUILD/aarch64-apple-ios/release/$LIB" -headers "$OUT/Headers" \
  -library "$SIM/$LIB" -headers "$OUT/Headers" \
  -output "$OUT/GhostcalCrypto.xcframework"

echo "XCFramework : $OUT/GhostcalCrypto.xcframework"
echo "Liaisons Swift : $OUT/Generated"
