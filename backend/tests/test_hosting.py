import pytest

import app as flask_app


@pytest.fixture
def client():
    return flask_app.app.test_client()


@pytest.mark.parametrize(
    "origin",
    [
        "http://localhost",
        "http://127.0.0.1",
        "http://localhost:3000",
        "http://127.0.0.1:3000",
        "http://localhost:8081",
        "http://127.0.0.1:8081",
    ],
)
def test_cors_preflight_allows_only_configured_origins(client, origin):
    response = client.options(
        "/api/events",
        headers={
            "Origin": origin,
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "authorization,content-type",
        },
    )

    assert response.status_code == 200
    assert response.headers["Access-Control-Allow-Origin"] == origin
    assert "POST" in response.headers["Access-Control-Allow-Methods"]
    assert "Authorization" in response.headers["Access-Control-Allow-Headers"]
    assert "Content-Type" in response.headers["Access-Control-Allow-Headers"]
    assert "Origin" in response.vary
    assert "Access-Control-Allow-Credentials" not in response.headers


@pytest.mark.parametrize(
    "origin",
    [
        "https://localhost",
        "http://localhost:5000",
        "https://example.test",
    ],
)
def test_cors_does_not_allow_unlisted_origins(client, origin):
    response = client.get(
        "/api/public-config.js",
        headers={"Origin": origin},
    )

    assert "Access-Control-Allow-Origin" not in response.headers


def test_cors_allows_configured_deployment_origin(client, monkeypatch):
    origin = "https://tutormatch.onrender.com"
    monkeypatch.setenv("CORS_ALLOWED_ORIGINS", f"{origin}/")
    monkeypatch.setattr(
        flask_app,
        "CORS_ALLOWED_ORIGINS",
        flask_app._configured_cors_origins(),
    )

    response = client.options(
        "/api/me/photo",
        headers={
            "Origin": origin,
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "authorization,content-type",
        },
    )

    assert response.headers["Access-Control-Allow-Origin"] == origin


def test_health_route_and_legacy_api_alias(client, monkeypatch):
    monkeypatch.setattr(flask_app.db, "test_connection", lambda: True)

    assert client.get("/health").get_json() == {"ok": True}
    assert client.get("/api/health").get_json() == {"ok": True}

    monkeypatch.setattr(flask_app.db, "test_connection", lambda: False)
    unavailable = client.get("/health")
    assert unavailable.status_code == 503
    assert unavailable.get_json() == {"ok": False}


def test_public_config_exposes_site_key_only_when_both_keys_are_configured(
    client,
    monkeypatch,
):
    monkeypatch.setenv("RECAPTCHA_SITE_KEY", "public-site-key")
    monkeypatch.setenv("RECAPTCHA_SECRET_KEY", "private-secret-key")

    response = client.get("/api/public-config")

    assert response.status_code == 200
    assert response.get_json() == {
        "recaptchaEnabled": True,
        "recaptchaSiteKey": "public-site-key",
    }
    assert b"private-secret-key" not in response.data
    assert response.headers["Cache-Control"] == "no-store"


def test_public_config_rejects_partial_recaptcha_configuration(
    client,
    monkeypatch,
):
    monkeypatch.setenv("RECAPTCHA_SITE_KEY", "public-site-key")
    monkeypatch.delenv("RECAPTCHA_SECRET_KEY", raising=False)

    response = client.get("/api/public-config")

    assert response.status_code == 503
    assert response.get_json()["error"]["code"] == "CAPTCHA_CONFIG_ERROR"
    assert b"public-site-key" not in response.data
