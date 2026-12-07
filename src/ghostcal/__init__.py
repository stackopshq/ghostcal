"""GhostCal — fast, correct scheduling.

Hexagonal layout:
    domain/         pure business logic, zero I/O (availability engine, booking rules)
    application/    use cases + ports (protocol interfaces implemented by infrastructure)
    infrastructure/ adapters: db, calendars, email, payments, cache
    presentation/   FastAPI routers, schemas, auth
"""

from importlib.metadata import PackageNotFoundError, version

# Read from the installed distribution, that is from `pyproject.toml`, the file the release
# process bumps and the tag pipeline checks. A literal here said 0.1.0 on `/health` of a v0.2.1
# image (measured on 2026-12-07): a number written by hand is wrong from the next release on.
try:
    __version__ = version("ghostcal")
except PackageNotFoundError:  # pragma: no cover - a source tree run without `uv sync`
    __version__ = "0+unknown"
