#!/usr/bin/env python3
"""Soumet GhostCal iOS à la revue de l'App Store, après testflight.py.

Prend le dernier build traité de la version de project.yml (MARKETING_VERSION), crée ou
reprend la version App Store de ce numéro, y attache le build, pose « Nouveautés » en
français et en anglais, puis l'envoie en revue. Le reste de la fiche (captures, description,
compte de démonstration, mode de publication) reste celui de la version précédente, qu'Apple
recopie.

    tools/ios/soumission.py          # dernier build de la version de project.yml
    tools/ios/soumission.py 17       # le build 17

WHATS_NEW_FR / WHATS_NEW_EN remplacent les textes par défaut. SOUMETTRE=non prépare tout
sans envoyer. Clé : ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (asc-key.sh).
"""

from __future__ import annotations

import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from testflight import BUNDLE, Refus, appel

MODIFIABLES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
}
NOUVEAUTES = {
    "fr-FR": (
        "GhostCal est réécrit en natif pour iPhone et iPad.\n"
        "- Agenda en jour, semaine, mois, année et liste\n"
        "- Tâches, réunions, sondages, types de rendez-vous et disponibilités\n"
        "- Widgets d'écran d'accueil, titres masqués par défaut\n"
        "- Jusqu'à trois rappels par événement\n"
        "- Chiffrement post-quantique (X25519 + ML-KEM-768) pour les nouvelles clés"
    ),
    "en-US": (
        "GhostCal is rewritten natively for iPhone and iPad.\n"
        "- Day, week, month, year and list views\n"
        "- Tasks, meetings, polls, booking types and availability\n"
        "- Home screen widgets, titles hidden by default\n"
        "- Up to three reminders per event\n"
        "- Post-quantum encryption (X25519 + ML-KEM-768) for new keys"
    ),
}


def version_du_projet() -> str:
    yml = pathlib.Path(__file__).resolve().parents[2] / "apps/ios/project.yml"
    m = re.search(r'MARKETING_VERSION:\s*"?([0-9.]+)"?', yml.read_text())
    if not m:
        raise SystemExit("MARKETING_VERSION introuvable dans apps/ios/project.yml")
    return m.group(1)


def main(numero: str | None) -> None:
    for nom in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_PATH"):
        if not os.environ.get(nom):
            raise SystemExit(f"{nom} is not set")
    app = appel("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
    version = version_du_projet()

    filtre = f"/builds?filter[app]={app}&filter[processingState]=VALID&sort=-uploadedDate&limit=1"
    if numero:
        filtre += f"&filter[version]={numero}"
    else:
        filtre += f"&filter[preReleaseVersion.version]={version}"
    builds = appel("GET", filtre)["data"]
    if not builds:
        raise SystemExit(f"aucun build traité pour {version} {numero or ''}: lancer ios-testflight")
    bid = builds[0]["id"]
    print(f"== build {builds[0]['attributes']['version']} de {version}")

    versions = appel("GET", f"/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
    for v in versions:
        a = v["attributes"]
        etat = a.get("appStoreState") or a.get("appVersionState")
        print(f"   version {a['versionString']} : {etat}")
    meme = [v for v in versions if v["attributes"]["versionString"] == version]
    ouverte = [v for v in versions if (v["attributes"].get("appStoreState") in MODIFIABLES)]
    if meme and meme[0]["attributes"].get("appStoreState") not in MODIFIABLES:
        raise SystemExit(
            f"la version {version} est « {meme[0]['attributes'].get('appStoreState')} » :"
            " monter MARKETING_VERSION pour une nouvelle soumission"
        )
    if meme:
        vid = meme[0]["id"]
    elif ouverte:
        vid = ouverte[0]["id"]
        appel(
            "PATCH",
            f"/appStoreVersions/{vid}",
            {
                "data": {
                    "type": "appStoreVersions",
                    "id": vid,
                    "attributes": {"versionString": version},
                }
            },
        )
    else:
        vid = appel(
            "POST",
            "/appStoreVersions",
            {
                "data": {
                    "type": "appStoreVersions",
                    "attributes": {"platform": "IOS", "versionString": version},
                    "relationships": {"app": {"data": {"type": "apps", "id": app}}},
                }
            },
        )["data"]["id"]
    print(f"== version App Store {version}")

    appel(
        "PATCH",
        f"/appStoreVersions/{vid}/relationships/build",
        {"data": {"type": "builds", "id": bid}},
    )
    print("== build attaché")

    for loc in appel("GET", f"/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]:
        langue = loc["attributes"]["locale"]
        cle = "WHATS_NEW_" + langue[:2].upper()
        texte = os.environ.get(cle) or NOUVEAUTES.get(langue) or NOUVEAUTES["en-US"]
        try:
            appel(
                "PATCH",
                f"/appStoreVersionLocalizations/{loc['id']}",
                {
                    "data": {
                        "type": "appStoreVersionLocalizations",
                        "id": loc["id"],
                        "attributes": {"whatsNew": texte},
                    }
                },
            )
            print(f"   nouveautés {langue}")
        except Refus as e:
            print(f"   nouveautés {langue} refusées ({e.code}), laissées telles quelles")

    try:
        detail = appel("GET", f"/appStoreVersions/{vid}/appStoreReviewDetail")["data"]
        a = (detail or {}).get("attributes") or {}
        print(
            "   compte de démonstration :",
            "présent" if a.get("demoAccountName") else "ABSENT",
            "| requis :",
            a.get("demoAccountRequired"),
        )
    except Refus:
        print("   compte de démonstration : aucun détail de revue sur cette version")

    if os.environ.get("SOUMETTRE", "oui").lower() in ("non", "no", "0"):
        print("== prêt, non soumis (SOUMETTRE=non)")
        return

    encours = appel(
        "GET",
        f"/reviewSubmissions?filter[app]={app}&filter[platform]=IOS"
        "&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES",
    )["data"]
    if encours:
        sid = encours[0]["id"]
    else:
        sid = appel(
            "POST",
            "/reviewSubmissions",
            {
                "data": {
                    "type": "reviewSubmissions",
                    "attributes": {"platform": "IOS"},
                    "relationships": {"app": {"data": {"type": "apps", "id": app}}},
                }
            },
        )["data"]["id"]
    items = appel("GET", f"/reviewSubmissions/{sid}/items")["data"]
    if not items:
        appel(
            "POST",
            "/reviewSubmissionItems",
            {
                "data": {
                    "type": "reviewSubmissionItems",
                    "relationships": {
                        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}},
                    },
                }
            },
        )
    appel(
        "PATCH",
        f"/reviewSubmissions/{sid}",
        {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}},
    )
    print(f"== {version} envoyée en revue à Apple")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else None)
