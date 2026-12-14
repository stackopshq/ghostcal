"""Le profil Developer ID de GhostCal pour macOS : trouvé, ou créé, puis écrit.

`keychain-access-groups` (Release.entitlements) impose un profil de provisionnement
dès l'archive. Le Mac de CI n'a que le certificat Developer ID : ce script demande à
App Store Connect, avec la clé d'API de la CI, le profil `MAC_APP_DIRECT` de
ch.stackops.ghostcal lié à ce certificat-là. Il le crée s'il n'en existe aucun
d'actif (un profil expire avec son certificat), puis l'écrit dans SORTIE.

  profil_devid.py NUMERO_DE_SERIE SORTIE
  → affiche « NOM\tUUID »

NUMERO_DE_SERIE : celui du certificat importé dans le trousseau de la CI
(openssl x509 -serial), pour ne jamais lier le profil à un autre certificat.
"""

from __future__ import annotations

import base64
import pathlib
import sys
from datetime import datetime, timezone

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "ios"))
from testflight import BUNDLE, appel

TYPE = "MAC_APP_DIRECT"
PREFIXE = "GhostCal Developer ID CI"


def normaliser(serie: str) -> str:
    return serie.split("=")[-1].strip().upper().lstrip("0")


def certificat(serie: str) -> str:
    # Les certificats Developer ID récents (intermédiaire G2, depuis 2022) ont le type
    # DEVELOPER_ID_APPLICATION_G2 : on les prend tous, et c'est le numéro de série qui choisit.
    lus = appel("GET", "/certificates?limit=200")
    vus = []
    for c in lus["data"]:
        a = c["attributes"]
        vus.append(f"{a.get('certificateType')} {a.get('serialNumber')}")
        if normaliser(a.get("serialNumber", "")) == normaliser(serie):
            return c["id"]
    print("certificats du compte :\n  " + "\n  ".join(vus), file=sys.stderr)
    sys.exit(f"aucun certificat de numéro {serie} dans le compte")


def identifiant_appli() -> str:
    lus = appel("GET", f"/bundleIds?filter[identifier]={BUNDLE}&limit=20")
    exacts = [b for b in lus["data"] if b["attributes"]["identifier"] == BUNDLE]
    if not exacts:
        sys.exit(f"identifiant d'appli {BUNDLE} introuvable")
    # Un identifiant iOS sert aussi au Mac depuis 2020 ; MAC_OS ou UNIVERSAL d'abord.
    exacts.sort(key=lambda b: b["attributes"].get("platform") == "IOS")
    return exacts[0]["id"]


def profil_actif(appli: str, cert: str) -> dict | None:
    lus = appel(
        "GET",
        f"/profiles?filter[profileType]={TYPE}&filter[profileState]=ACTIVE"
        "&include=bundleId,certificates&limit=200",
    )
    for p in lus["data"]:
        rel = p["relationships"]
        if not p["attributes"]["name"].startswith(PREFIXE):
            continue
        if rel["bundleId"]["data"]["id"] != appli:
            continue
        if cert in {c["id"] for c in rel["certificates"]["data"]}:
            return p
    return None


def creer(appli: str, cert: str) -> dict:
    # timezone.utc et non UTC : le Python du Mac de CI est celui de Xcode, en 3.9.
    nom = f"{PREFIXE} {datetime.now(timezone.utc):%Y%m%d}"  # noqa: UP017
    corps = {
        "data": {
            "type": "profiles",
            "attributes": {"name": nom, "profileType": TYPE},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": appli}},
                "certificates": {"data": [{"type": "certificates", "id": cert}]},
            },
        }
    }
    print(f"profil {nom} créé", file=sys.stderr)
    return appel("POST", "/profiles", corps)["data"]


def main(serie: str, sortie: str) -> None:
    cert = certificat(serie)
    appli = identifiant_appli()
    profil = profil_actif(appli, cert)
    if profil is None:
        profil = creer(appli, cert)
    else:
        # La liste ne porte pas toujours le contenu : on le relit.
        profil = appel("GET", f"/profiles/{profil['id']}")["data"]
    attributs = profil["attributes"]
    pathlib.Path(sortie).write_bytes(base64.b64decode(attributs["profileContent"]))
    print(f"{attributs['name']}\t{attributs['uuid']}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
