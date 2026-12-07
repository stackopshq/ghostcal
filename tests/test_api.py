"""Smoke test for the FastAPI app wiring."""

from __future__ import annotations

import tomllib
from pathlib import Path

from fastapi.testclient import TestClient

from ghostcal.presentation.api import app


def test_health_ok() -> None:
    """`/health` reports the version of `pyproject.toml`, the one the release tag is checked
    against. Compared with the file and not with `ghostcal.__version__`: the module said 0.1.0
    in the v0.2.1 image, and a test that compares the module with itself could not see it."""
    pyproject = tomllib.loads((Path(__file__).parents[1] / "pyproject.toml").read_text())
    client = TestClient(app)
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "version": pyproject["project"]["version"]}


def test_scheduling_routes_are_mounted() -> None:
    paths = app.openapi()["paths"]
    base = "/v1/orgs/{org_slug}/event-types/{event_slug}"
    assert f"{base}/availability" in paths
    assert "get" in paths[f"{base}/availability"]
    assert f"{base}/bookings" in paths
    assert "post" in paths[f"{base}/bookings"]


def test_calendar_subscription_routes_are_mounted() -> None:
    # Subscriptions live under /v1/me/calendar/* like the rest of the calendar API — the frontend
    # client calls these exact paths, so a prefix drift here is a silent 404 in the browser.
    paths = app.openapi()["paths"]
    assert "get" in paths["/v1/me/calendar/subscriptions"]
    assert "post" in paths["/v1/me/calendar/subscriptions"]
    assert "post" in paths["/v1/me/calendar/subscriptions/{subscription_id}/refresh"]
    assert "delete" in paths["/v1/me/calendar/subscriptions/{subscription_id}"]


def test_weather_routes_are_mounted() -> None:
    paths = app.openapi()["paths"]
    assert "get" in paths["/v1/me/weather"]
    assert "get" in paths["/v1/me/weather/geocode"]


def test_oidc_routes_are_mounted() -> None:
    paths = app.openapi()["paths"]
    assert "get" in paths["/v1/auth/oidc/login"]
    assert "get" in paths["/v1/auth/oidc/callback"]
    assert "get" in paths["/v1/auth/config"]
    assert "post" in paths["/v1/auth/zk-keys"]  # first-time SSO key setup


def test_config_serves_the_privacy_url() -> None:
    """L'adresse de la politique vient du déploiement, pas du paquet JavaScript.

    Ce test existe parce que le contraire a été livré : une `NEXT_PUBLIC_PRIVACY_URL`,
    que Next grave à la construction. L'auto-hébergeur tire l'image publiée, donc la
    poser chez lui n'aurait rien changé — et rien ne le lui aurait dit. C'est
    l'incident mesuré le 2026-08-16 sur Apollo, sous une autre variable.

    Le défaut vise une instance hébergée par StackOps ; il est faux pour toute autre,
    où le responsable du traitement est l'hébergeur. D'où la possibilité d'en changer
    **à l'exécution**, qui est tout l'objet de ce champ.
    """
    client = TestClient(app)
    corps = client.get("/v1/auth/config").json()
    assert corps["privacy_url"] == "https://ghostsuite.cloud/confidentialite/"


def test_oidc_routes_404_when_disabled() -> None:
    # OIDC is off by default; the routes must behave as if absent (no info leak, no 500).
    client = TestClient(app)
    assert client.get("/v1/auth/oidc/login", follow_redirects=False).status_code == 404
    # The field, not the whole body. Asserting the entire payload made this test fail the day an
    # unrelated capability joined it, which says nothing about OIDC being off.
    assert client.get("/v1/auth/config").json()["oidc_enabled"] is False
