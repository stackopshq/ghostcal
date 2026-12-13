#!/usr/bin/env python3
"""Lecture seule : ce qu'App Store Connect attend comme captures pour GhostCal iOS.

Les types de jeux de captures de chaque version (dont la dernière acceptée), la taille d'une
capture par jeu, les emplacements (« placements ») de l'App Asset Library de la version en
préparation, et les erreurs entières. Ne modifie rien.
"""

from __future__ import annotations

import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from testflight import BUNDLE, Refus, appel


def lire(chemin: str) -> dict:
    try:
        return appel("GET", chemin)
    except Refus as e:
        print(f"   {chemin} : refus {e.code}")
        print("   " + str(e)[:4000].replace("\n", "\n   "))
        return {}


def montrer(titre: str, donnees: object, limite: int = 6000) -> None:
    print(f"--- {titre}")
    print(json.dumps(donnees, indent=1, ensure_ascii=False)[:limite])


def main() -> None:
    app = appel("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
    versions = appel("GET", f"/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5")["data"]
    for v in versions[:3]:
        a = v["attributes"]
        print(f"== version {a['versionString']} ({a.get('appStoreState')}) {v['id']}")
        locs = lire(f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations").get("data", [])
        for loc in locs:
            print(f"  localisation {loc['attributes']['locale']} {loc['id']}")
            jeux = lire(f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets?limit=50")
            for j in jeux.get("data", []):
                captures = lire(f"/appScreenshotSets/{j['id']}/appScreenshots?limit=50").get(
                    "data", []
                )
                taille = ""
                if captures:
                    c = captures[0]["attributes"]
                    ia = c.get("imageAsset") or {}
                    etat = (c.get("assetDeliveryState") or {}).get("state")
                    erreurs = (c.get("assetDeliveryState") or {}).get("errors")
                    taille = f"{ia.get('width')}x{ia.get('height')} {etat} {erreurs or ''}"
                genre = j["attributes"]["screenshotDisplayType"]
                print(f"    jeu {genre} : {len(captures)} ({taille})")
            if a.get("appStoreState") == "PREPARE_FOR_SUBMISSION":
                montrer(
                    "placements",
                    lire(f"/appStoreVersionLocalizations/{loc['id']}/placements?limit=50"),
                )
    for chemin in (
        f"/apps/{app}/assetLibrary?limit=5",
        "/appAssetLibraryRefData",
        f"/apps/{app}/appAssetLibraryRefData",
    ):
        montrer(chemin, lire(chemin), 4000)


if __name__ == "__main__":
    main()
