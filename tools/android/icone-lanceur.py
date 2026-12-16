#!/usr/bin/env python3
"""L'icône de lancement Android de GhostCal : le fantôme sur fond blanc, comme GhostPass.

    GHOSTSUITE=../ghostsuite uv run --with pillow tools/android/icone-lanceur.py

Produit, dans apps/android/app/src/main/res/ :

- une icône **adaptative** (Android 8 et plus) : fond blanc (`@color/fond_icone`), le
  fantôme en premier plan, et le même premier plan en couche **monochrome**. C'est elle qui
  laisse le choix à l'utilisateur : avec les icônes à thème d'Android 13 et plus, le
  lanceur teinte le fantôme aux couleurs du système, sombres en mode sombre. Sans elles,
  l'icône reste blanche. C'est le pendant de l'icône sombre qu'iOS propose ;
- les icônes **classiques** (Android 7), carrée et ronde, sur le même fond blanc.

Les proportions sont celles de GhostPass, mesurées sur ses PNG : le fantôme occupe 53 %
de la hauteur de la toile adaptative (108 dp, la zone sûre en fait 72) et 54 % de
l'icône classique, centré. Deux produits frères posés côte à côte sur un écran d'accueil
doivent avoir la même taille.

La source est le logo rempli de la charte, `assets/ghostcal/favicon.svg` du dépôt
ghostsuite : le logo au trait disparaît aux petites tailles.
"""

import io
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

PRODUIT = Path(__file__).resolve().parents[2]
RES = PRODUIT / "apps/android/app/src/main/res"
SUITE = Path(os.environ.get("GHOSTSUITE", PRODUIT.parent / "ghostsuite"))
SOURCE = SUITE / "assets/ghostcal/favicon.svg"

DENSITES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
PART_ADAPTATIVE = 230 / 432
PART_CLASSIQUE = 104 / 192

ADAPTATIVE = """<?xml version="1.0" encoding="utf-8"?>
<!-- Produit par tools/android/icone-lanceur.py. Ne pas retoucher : régénérer. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/fond_icone" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""

COULEURS = """<?xml version="1.0" encoding="utf-8"?>
<!-- Produit par tools/android/icone-lanceur.py. -->
<resources>
    <color name="fond_icone">#FFFFFF</color>
</resources>
"""


def fantome(hauteur: int) -> Image.Image:
    """Le fantôme rogné à sa silhouette, à la hauteur demandée."""
    # Le SVG a des marges : on le rend plus grand, on rogne, puis on ramène à la hauteur.
    png = subprocess.run(
        ["rsvg-convert", "-h", str(hauteur * 4), str(SOURCE)], capture_output=True, check=True
    ).stdout
    image = Image.open(io.BytesIO(png)).convert("RGBA")
    image = image.crop(image.getbbox())
    largeur = round(image.width * hauteur / image.height)
    return image.resize((largeur, hauteur), Image.LANCZOS)


def centrer(toile: Image.Image, motif: Image.Image) -> Image.Image:
    position = ((toile.width - motif.width) // 2, (toile.height - motif.height) // 2)
    toile.alpha_composite(motif, position)
    return toile


def main() -> None:
    if not SOURCE.is_file():
        sys.exit(f"logo introuvable : {SOURCE} (GHOSTSUITE doit désigner un clone de ghostsuite)")
    for nom, facteur in DENSITES.items():
        dossier = RES / f"mipmap-{nom}"
        dossier.mkdir(parents=True, exist_ok=True)

        cote = round(108 * facteur)
        motif = fantome(round(cote * PART_ADAPTATIVE))
        premier_plan = centrer(Image.new("RGBA", (cote, cote)), motif)
        premier_plan.save(dossier / "ic_launcher_foreground.png", optimize=True)

        cote = round(48 * facteur)
        motif = fantome(round(cote * PART_CLASSIQUE))
        carree = centrer(Image.new("RGBA", (cote, cote), "white"), motif)
        carree.convert("RGB").save(dossier / "ic_launcher.png", optimize=True)

        ronde = centrer(Image.new("RGBA", (cote, cote), "white"), motif)
        masque = Image.new("L", (cote, cote))
        ImageDraw.Draw(masque).ellipse((0, 0, cote - 1, cote - 1), fill=255)
        ronde.putalpha(masque)
        ronde.save(dossier / "ic_launcher_round.png", optimize=True)
        print(f"  mipmap-{nom:8s} premier plan {round(108 * facteur)} px, classique {cote} px")

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    for nom in ("ic_launcher", "ic_launcher_round"):
        (anydpi / f"{nom}.xml").write_text(ADAPTATIVE)
    (RES / "values/couleurs_icone.xml").write_text(COULEURS)


if __name__ == "__main__":
    main()
