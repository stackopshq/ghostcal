"""URL slugs for public pages (booking types, polls)."""

from __future__ import annotations

import secrets
import unicodedata


def slugify(title: str, *, max_length: int, fallback: str) -> str:
    """An ASCII slug with a random suffix, e.g. ``"Découverte 15'"`` -> ``decouverte-15-3fa2c1``.

    Accented letters are transliterated (é -> e, ß -> ss) rather than kept: a kept "é"
    made links like ``/clara/d%C3%A9couverte-…`` that read as broken once copied.
    The random suffix guarantees uniqueness without surfacing slug conflicts.
    """
    ascii_title = (
        unicodedata.normalize("NFKD", title.replace("ß", "ss"))
        .encode("ascii", "ignore")
        .decode("ascii")
        .lower()
    )
    base = "".join(c if c.isalnum() else "-" for c in ascii_title)
    base = "-".join(filter(None, base.split("-")))[:max_length].strip("-") or fallback
    return f"{base}-{secrets.token_hex(3)}"


def handle_base(name: str, *, max_length: int = 60) -> str:
    """The readable part of a personal page address: ``"Clara Allioli"`` -> ``clara-allioli``.

    Same transliteration as :func:`slugify`, without the random suffix: the first
    holder of a name gets it bare, a later one gets :func:`slugify`'s suffix.
    """
    ascii_name = (
        unicodedata.normalize("NFKD", name.replace("ß", "ss"))
        .encode("ascii", "ignore")
        .decode("ascii")
        .lower()
    )
    base = "".join(c if c.isalnum() else "-" for c in ascii_name)
    return "-".join(filter(None, base.split("-")))[:max_length].strip("-") or "agenda"
