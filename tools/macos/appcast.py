#!/usr/bin/env python3
"""Ajoute en tête du flux Sparkle de GhostCal pour macOS l'entrée d'une image disque.

    python3 tools/macos/appcast.py APPCAST DMG SIGNATURE NOTES_MD

APPCAST est site/static/ghostcal/appcast.xml du dépôt ghostsuite. SIGNATURE est la sortie de
`sign_update` (`sparkle:edSignature="…" length="…"`). La version, le numéro de build et l'adresse
de téléchargement viennent de apps/mobile/pubspec.yaml ; la description, des notes de version
(docs/releases/mobile-vX.Y.Z.md), dont seuls les paragraphes sont repris.

Refuse d'écrire une version déjà présente : la signer deux fois pousserait deux fois le même
binaire au parc.
"""

from __future__ import annotations

import email.utils
import html
import pathlib
import re
import sys

PRODUIT = pathlib.Path(__file__).resolve().parents[2]
DEPOT = "stackopshq/ghostcal"


def main(appcast: str, dmg: str, signature: str, notes: str) -> None:
    pubspec = (PRODUIT / "apps/mobile/pubspec.yaml").read_text()
    version, build = re.search(r"^version: *([\d.]+)\+(\d+)", pubspec, re.M).groups()
    flux = pathlib.Path(appcast)
    texte = flux.read_text()
    if f"<sparkle:shortVersionString>{version}<" in texte:
        sys.exit(f"{version} est déjà dans {appcast} : rien d'écrit")
    if not re.fullmatch(r'sparkle:edSignature="[A-Za-z0-9+/=]+" length="\d+"', signature.strip()):
        sys.exit(f"signature inattendue : {signature!r}")
    taille = pathlib.Path(dmg).stat().st_size
    if f'length="{taille}"' not in signature:
        sys.exit(f"la signature annonce une autre taille que l'image ({taille} octets)")
    paragraphes = [
        " ".join(p.split())
        for p in pathlib.Path(notes).read_text().split("\n\n")
        if p.strip() and not p.lstrip().startswith(("#", "-", "*", "|", "`"))
    ]
    corps = "\n".join(f"        <p>{html.escape(p).replace('**', '')}</p>" for p in paragraphes[:3])
    nom = pathlib.Path(dmg).name
    url = f"https://github.com/{DEPOT}/releases/download/mobile-v{version}/{nom}"
    item = f"""    <item>
      <title>{version}</title>
      <pubDate>{email.utils.formatdate(localtime=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>12.0</sparkle:minimumSystemVersion>
      <description><![CDATA[
{corps}
      ]]></description>
      <enclosure url="{url}" type="application/octet-stream" {signature.strip()} />
    </item>
"""
    repere = "    <item>"
    if texte.count(repere) == 0:
        sys.exit(f"aucun <item> dans {appcast} : format inattendu")
    flux.write_text(texte.replace(repere, item + repere, 1))
    print(f"{appcast} : {version} ({build}) en tête, {taille} octets, {url}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
