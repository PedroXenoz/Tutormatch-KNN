import hashlib
import uuid
from datetime import timedelta

import pytest

import db
import app as flask_app
from security import hash_otp, hash_password, hash_reset_token, now_utc


@pytest.fixture
def client():
    return flask_app.app.test_client()


@pytest.fixture
def make_user():
    emails = []

    def create(*, verified=True, role="student"):
        email = f"phase2-{uuid.uuid4().hex}@example.test"
        verified_at = now_utc() if verified else None
        user_id = db.execute(
            """
            INSERT INTO users
                (role, name, first_name, last_name, email, password_hash,
                 email_verified_at, status)
            VALUES (%s, %s, %s, %s, %s, %s, %s, 'active')
            RETURNING id
            """,
            (
                role,
                "Phase Two",
                "Phase",
                "Two",
                email,
                hash_password("CorrectPass123"),
                verified_at,
            ),
        )
        emails.append(email)
        return {"id": user_id, "email": email}

    yield create
    for email in emails:
        db.execute("DELETE FROM users WHERE email = %s", (email,))


def _client_ip():
    return f"198.51.100.{uuid.uuid4().int % 250 + 1}"


def _login(client, email, password="CorrectPass123"):
    return client.post(
        "/api/auth/login",
        json={"email": email, "password": password},
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )


def test_login_issues_bearer_tokens_and_me_requires_access_token(
    client,
    make_user,
):
    user = make_user()

    response = _login(client, user["email"])

    assert response.status_code == 200
    body = response.get_json()
    assert body["tokenType"] == "Bearer"
    assert body["expiresIn"] == 900
    assert body["accessToken"]
    assert body["refreshToken"]
    assert body["user"]["id"] == user["id"]
    assert response.headers.get("Set-Cookie") is None
    stored = db.query_one(
        "SELECT token_digest FROM refresh_tokens WHERE user_id = %s",
        (user["id"],),
    )
    assert stored["token_digest"] == hashlib.sha256(
        body["refreshToken"].encode()
    ).hexdigest()

    me = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {body['accessToken']}"},
    )
    assert me.status_code == 200
    assert me.get_json()["user"]["email"] == user["email"]

    unauthorized = client.get("/api/auth/me")
    assert unauthorized.status_code == 401
    assert client.get("/api/csrf").status_code == 404


def test_admin_auth_does_not_require_profile_onboarding(
    client,
    make_user,
):
    user = make_user(role="admin")

    login = _login(client, user["email"])

    assert login.status_code == 200
    body = login.get_json()
    assert body["onboardingRequired"] is False
    assert body["user"]["onboardingRequired"] is False

    me = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {body['accessToken']}"},
    )
    assert me.status_code == 200
    assert me.get_json()["onboardingRequired"] is False


def test_admin_api_rejects_non_admin_and_anonymous_requests(client, make_user):
    user = make_user()
    tokens = _login(client, user["email"]).get_json()
    admin_url = "/api/admin/overview"

    anonymous = client.get(admin_url)
    forbidden = client.get(
        admin_url,
        headers={"Authorization": f"Bearer {tokens['accessToken']}"},
    )

    assert anonymous.status_code == 401
    assert forbidden.status_code == 403


def test_refresh_rotates_tokens_and_reuse_revokes_the_family(
    client,
    make_user,
):
    user = make_user()
    login = _login(client, user["email"]).get_json()

    rotated = client.post(
        "/api/auth/refresh",
        json={"refreshToken": login["refreshToken"]},
    )
    assert rotated.status_code == 200
    next_pair = rotated.get_json()
    assert next_pair["tokenType"] == "Bearer"
    assert next_pair["expiresIn"] == 900
    assert next_pair["refreshToken"] != login["refreshToken"]

    reused = client.post(
        "/api/auth/refresh",
        json={"refreshToken": login["refreshToken"]},
    )
    assert reused.status_code == 401
    assert reused.get_json()["error"]["code"] == "REFRESH_TOKEN_REUSED"

    rows = db.query_all(
        "SELECT revoked_at FROM refresh_tokens WHERE user_id = %s",
        (user["id"],),
    )
    assert len(rows) == 2
    assert all(row["revoked_at"] is not None for row in rows)


def test_logout_revokes_body_refresh_token_without_cookie_or_bearer(
    client,
    make_user,
):
    user = make_user()
    tokens = _login(client, user["email"]).get_json()

    response = client.post(
        "/api/auth/logout",
        json={"refreshToken": tokens["refreshToken"]},
    )

    digest = hashlib.sha256(tokens["refreshToken"].encode()).hexdigest()
    row = db.query_one(
        "SELECT revoked_at FROM refresh_tokens WHERE token_digest = %s",
        (digest,),
    )
    assert response.status_code == 204
    assert response.data == b""
    assert response.headers.get("Set-Cookie") is None
    assert row["revoked_at"] is not None


def test_email_verification_returns_token_pair(client, make_user):
    user = make_user(verified=False)
    db.execute(
        """
        INSERT INTO email_otps (user_id, otp_hash, expires_at)
        VALUES (%s, %s, %s)
        """,
        (user["id"], hash_otp("123456"), now_utc() + timedelta(minutes=5)),
    )

    response = client.post(
        "/api/auth/verify-email",
        json={"email": user["email"], "otp": "123456"},
    )

    assert response.status_code == 200
    body = response.get_json()
    assert body["tokenType"] == "Bearer"
    assert body["expiresIn"] == 900
    assert body["accessToken"]
    assert body["refreshToken"]
    assert body["user"]["email"] == user["email"]
    assert response.headers.get("Set-Cookie") is None


def test_signup_otp_verification_and_login_flow(client, monkeypatch):
    email = f"phase2-signup-{uuid.uuid4().hex}@example.test"
    monkeypatch.setattr(flask_app, "generate_otp", lambda: "654321")
    monkeypatch.setattr(flask_app.mailer, "send_otp_email", lambda *args: True)
    body = {
        "role": "student",
        "firstName": "Phase",
        "lastName": "Two",
        "email": email,
        "password": "CorrectPass123",
        "confirmPassword": "CorrectPass123",
        "terms": True,
        "birthdate": "2000-01-01",
        "bio": "A test bio for authentication.",
        "barangay": "Del Pilar",
        "city": "Cabadbaran City",
        "availability": [
            {"day": "tue", "start": "18:00", "end": "20:00"}
        ],
        "securityQuestions": [
            {"key": "childhood_street", "answer": "Mabini Street"},
            {"key": "first_pet", "answer": "Bantay"},
            {"key": "mother_maiden", "answer": "Santos"},
        ],
    }

    try:
        unsupported_location = client.post(
            "/api/auth/register",
            json={**body, "city": "Butuan City"},
            environ_overrides={"REMOTE_ADDR": _client_ip()},
        )
        assert unsupported_location.status_code == 400
        assert unsupported_location.get_json()["error"]["fields"]["city"] == (
            "Choose Cabadbaran City."
        )

        registered = client.post(
            "/api/auth/register",
            json=body,
            environ_overrides={"REMOTE_ADDR": _client_ip()},
        )
        assert registered.status_code == 201
        signup_body = registered.get_json()
        assert signup_body["verificationRequired"] is True
        assert "accessToken" not in signup_body

        verified = client.post(
            "/api/auth/verify-email",
            json={"email": email, "otp": "654321"},
        )
        assert verified.status_code == 200
        verify_body = verified.get_json()
        assert verify_body["tokenType"] == "Bearer"
        assert verify_body["expiresIn"] == 900
        assert verify_body["accessToken"]
        assert verify_body["refreshToken"]

        logged_in = _login(client, email)
        assert logged_in.status_code == 200
        assert logged_in.get_json()["accessToken"]
    finally:
        db.execute("DELETE FROM users WHERE email = %s", (email,))


def test_resend_otp_uses_same_generic_response_for_unknown_and_unverified(
    client,
    make_user,
    monkeypatch,
):
    user = make_user(verified=False)
    monkeypatch.setattr(flask_app, "send_verification_code", lambda user: True)

    unknown = client.post(
        "/api/auth/resend-otp",
        json={"email": f"missing-{uuid.uuid4().hex}@example.test"},
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )
    existing = client.post(
        "/api/auth/resend-otp",
        json={"email": user["email"]},
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )

    assert unknown.status_code == existing.status_code == 202
    assert unknown.get_json() == existing.get_json()


def test_password_reset_invalidates_access_and_refresh_tokens(
    client,
    make_user,
    monkeypatch,
):
    monkeypatch.setattr(flask_app.mailer, "send_security_alert", lambda *args: True)
    user = make_user()
    tokens = _login(client, user["email"]).get_json()
    reset_token = "phase-two-reset-" + uuid.uuid4().hex
    reset_id = db.execute(
        """
        INSERT INTO password_resets (user_id, token_hash, expires_at)
        VALUES (%s, %s, %s)
        RETURNING id
        """,
        (
            user["id"],
            hash_reset_token(reset_token),
            now_utc() + timedelta(minutes=30),
        ),
    )
    questions = [
        ("childhood_street", "Mabini Street"),
        ("first_pet", "Bantay"),
        ("mother_maiden", "Santos"),
    ]
    for slot, (key, answer) in enumerate(questions, start=1):
        db.execute(
            """
            INSERT INTO user_security_questions
                (user_id, slot, question_key, answer_hash)
            VALUES (%s, %s, %s, %s)
            """,
            (user["id"], slot, key, hash_password(answer.lower())),
        )

    response = client.post(
        "/api/auth/reset-password",
        json={
            "token": reset_token,
            "password": "NewSecure123",
            "answers": [
                {"key": key, "answer": answer}
                for key, answer in questions
            ],
        },
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )

    assert response.status_code == 200
    assert response.get_json()["message"].startswith("Password updated.")
    replay = client.post(
        "/api/auth/reset-password",
        json={
            "token": reset_token,
            "password": "OtherSecure123",
            "answers": [
                {"key": key, "answer": answer}
                for key, answer in questions
            ],
        },
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )
    assert replay.status_code == 400
    assert replay.get_json()["error"]["code"] == "INVALID_RESET_TOKEN"
    assert db.query_one(
        "SELECT used_at FROM password_resets WHERE id = %s",
        (reset_id,),
    )["used_at"] is not None
    assert client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {tokens['accessToken']}"},
    ).status_code == 401
    assert client.post(
        "/api/auth/refresh",
        json={"refreshToken": tokens["refreshToken"]},
    ).status_code == 401


def test_login_lockout_tiers_and_full_lock_counter_reset(
    client,
    make_user,
    monkeypatch,
):
    monkeypatch.setattr(flask_app.mailer, "send_security_alert", lambda *args: True)
    user = make_user()

    for threshold, seconds in ((3, 15), (6, 30), (9, 60), (12, 900)):
        while True:
            row = db.query_one(
                "SELECT failed_attempts FROM users WHERE id = %s",
                (user["id"],),
            )
            if row["failed_attempts"] >= threshold:
                break
            response = _login(client, user["email"], "WrongPass123")
            assert response.status_code == 401

        locked = db.query_one(
            "SELECT failed_attempts, locked_until FROM users WHERE id = %s",
            (user["id"],),
        )
        remaining = (locked["locked_until"] - now_utc()).total_seconds()
        assert locked["failed_attempts"] == threshold
        assert seconds - 2 <= remaining <= seconds

        if threshold == 12:
            blocked = _login(client, user["email"], "WrongPass123")
            assert blocked.status_code == 423
            assert db.query_one(
                "SELECT failed_attempts FROM users WHERE id = %s",
                (user["id"],),
            )["failed_attempts"] == 12
        else:
            db.execute(
                "UPDATE users SET locked_until = %s WHERE id = %s",
                (now_utc() - timedelta(seconds=1), user["id"]),
            )

    db.execute(
        "UPDATE users SET locked_until = %s WHERE id = %s",
        (now_utc() - timedelta(seconds=1), user["id"]),
    )
    response = _login(client, user["email"], "WrongPass123")
    assert response.status_code == 401
    reset = db.query_one(
        "SELECT failed_attempts, locked_until FROM users WHERE id = %s",
        (user["id"],),
    )
    assert reset["failed_attempts"] == 1
    assert reset["locked_until"] is None


def test_forgot_password_email_uses_flutter_reset_route(
    client,
    make_user,
    monkeypatch,
):
    sent_urls = []
    user = make_user()
    monkeypatch.setenv("APP_BASE_URL", "https://tutormatch-web.onrender.com/")
    monkeypatch.setattr(
        flask_app.mailer,
        "send_reset_email",
        lambda recipient, name, reset_url, expires: sent_urls.append(reset_url) or True,
    )

    response = client.post(
        "/api/auth/forgot-password",
        json={"email": user["email"]},
        environ_overrides={"REMOTE_ADDR": _client_ip()},
    )

    assert response.status_code == 202
    assert len(sent_urls) == 1
    assert sent_urls[0].startswith(
        "https://tutormatch-web.onrender.com/#/reset-password?token="
    )
