# ============================================================
# security.py — small, readable security helpers
#
# This file contains the reusable pieces:
#   - input validation
#   - password hashing
#   - OTP and reset-token generation/hashing
#   - JWT access and rotating refresh tokens
#   - role decorators
#   - security event logging
#   - per-IP rate limiting
# ============================================================

import base64
import binascii
import hashlib
import hmac
import json
import os
import re
import secrets
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from functools import wraps
from uuid import UUID, uuid4

from email_validator import EmailNotValidError, validate_email
from flask import g, jsonify, redirect, request
from werkzeug.security import check_password_hash, generate_password_hash

import db

# Password policy. Keep this in sync with the frontend hint:
# "Use 8+ characters with letters and numbers."
PASSWORD_MIN_LENGTH = 8
PASSWORD_MAX_LENGTH = 128

# OTP length. 6 digits = one million possible codes.
OTP_LENGTH = 6


# ------------------------------------------------------------
# Account recovery questions
#
# The bank below is a placeholder. Replace the tuple with the
# final Section 5 list from the project paper. Keys are stored
# in the database, so keep a key stable when the wording changes.
# ------------------------------------------------------------
SECURITY_QUESTIONS = (
    ("childhood_street", "What was the name of the street you grew up on?"),
    ("first_pet", "What was the name of your first pet?"),
    ("mother_maiden", "What is your mother's maiden name?"),
    ("first_school", "What elementary school did you attend?"),
    ("childhood_nickname", "What was your childhood nickname?"),
    ("favorite_teacher", "What was the name of your favorite teacher?"),
    ("first_job", "What was the name of your first employer?"),
    ("birth_city", "In what city or town were you born?"),
    ("favorite_food", "What is your favorite home-cooked food?"),
    ("childhood_friend", "What was the first name of your best childhood friend?"),
)
SECURITY_QUESTION_COUNT = 3
SECURITY_ANSWER_MIN_LENGTH = 2
SECURITY_ANSWER_MAX_LENGTH = 100


def security_question_text(key):
    """Return the wording for a bank key, or None."""
    for question_key, text in SECURITY_QUESTIONS:
        if question_key == key:
            return text
    return None


def normalize_security_answer(value):
    """Compare answers while ignoring case and extra spaces."""
    return " ".join(str(value or "").split()).lower()


def security_answer_error(value):
    """Return an error message, or None when the answer is usable."""
    answer = normalize_security_answer(value)
    if len(answer) < SECURITY_ANSWER_MIN_LENGTH:
        return "Enter an answer with at least 2 characters."
    if len(answer) > SECURITY_ANSWER_MAX_LENGTH:
        return "Keep each answer under 100 characters."
    return None


# ------------------------------------------------------------
# Time and request context
# ------------------------------------------------------------
def now_utc():
    """Return an aware UTC datetime for PostgreSQL TIMESTAMPTZ columns."""
    return datetime.now(timezone.utc)


def get_client_ip():
    """Best-effort client IP. Do not trust X-Forwarded-For here."""
    if request.remote_addr:
        return request.remote_addr[:45]
    return "0.0.0.0"


def get_user_agent():
    """Browser string, shortened to fit the database column."""
    return (request.headers.get("User-Agent") or "")[:255]


# ------------------------------------------------------------
# CAPTCHA — Google reCAPTCHA v2
# ------------------------------------------------------------
RECAPTCHA_VERIFY_URL = "https://www.google.com/recaptcha/api/siteverify"


def verify_recaptcha(token, remote_ip=None):
    """
    Ask Google whether a reCAPTCHA v2 token is valid.
    Returns (ok, reason). With no secret key configured the check is
    skipped so local development works without keys.
    """
    secret = (os.getenv("RECAPTCHA_SECRET_KEY") or "").strip()
    if not secret:
        return True, "not configured"

    token = (token or "").strip()
    if not token:
        return False, "missing token"

    payload = {"secret": secret, "response": token}
    if remote_ip:
        payload["remoteip"] = remote_ip

    body = urllib.parse.urlencode(payload).encode("utf-8")
    req = urllib.request.Request(
        RECAPTCHA_VERIFY_URL,
        data=body,
        method="POST",
        headers={"Content-Type": "application/x-www-form-urlencoded"},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as response:
            result = json.loads(response.read().decode("utf-8"))
    except Exception as exc:
        # Fail closed: a CAPTCHA we cannot verify must not let a login through.
        print(f"[security] reCAPTCHA verification failed: {exc}")
        return False, "verification unavailable"

    if result.get("success"):
        return True, "ok"
    codes = ",".join(result.get("error-codes") or ["invalid token"])
    return False, codes


# ------------------------------------------------------------
# Input validation
# ------------------------------------------------------------
def normalize_email(value):
    """
    Return a lowercase, validated email, or None.
    check_deliverability=False keeps the demo working offline.
    """
    value = (value or "").strip()
    if not value or len(value) > 254:
        return None
    try:
        # test_environment=True allows demo addresses like ana@example.test.
        # Set it to False when you use real email domains in production.
        result = validate_email(
            value,
            check_deliverability=False,
            test_environment=True,
        )
        return result.normalized.lower()
    except EmailNotValidError:
        return None


def password_error(password):
    """
    Return an error message, or None when the password is acceptable.
    The frontend also checks this, but the server must never trust it.
    """
    password = password or ""
    if len(password) < PASSWORD_MIN_LENGTH:
        return f"Use at least {PASSWORD_MIN_LENGTH} characters."
    if len(password) > PASSWORD_MAX_LENGTH:
        return f"Use no more than {PASSWORD_MAX_LENGTH} characters."
    if not re.search(r"[A-Za-z]", password):
        return "Include at least one letter."
    if not re.search(r"\d", password):
        return "Include at least one number."
    return None


def clean_name(value):
    """Return a trimmed name between 2 and 80 characters, or None."""
    value = re.sub(r"\s+", " ", (value or "").strip())
    if len(value) < 2 or len(value) > 80:
        return None
    return value


# Name parts are validated separately so digits and symbols cannot
# be used in a first, middle, or last name.
NAME_PART_MAX_LENGTH = 50


def clean_name_part(value):
    """
    Return one trimmed name part, or None.

    Letters (including ñ and accented letters), spaces, hyphens,
    apostrophes and periods are allowed. Digits and other symbols
    are rejected.
    """
    value = re.sub(r"\s+", " ", str(value or "").strip())
    if not value or len(value) > NAME_PART_MAX_LENGTH:
        return None
    if not any(character.isalpha() for character in value):
        return None
    if any(
        not (character.isalpha() or character in " .'-")
        for character in value
    ):
        return None
    return value


def compose_name(first_name, middle_name, last_name):
    """Build the display name stored in users.name."""
    parts = [
        part
        for part in (first_name, middle_name, last_name)
        if part
    ]
    return " ".join(parts)


def clean_role(value):
    """Only student and tutor can self-register. Admin is CLI-only."""
    return value if value in ("student", "tutor") else None


# ------------------------------------------------------------
# Password hashing
# ------------------------------------------------------------
def hash_password(password):
    """Werkzeug's default strong hash (scrypt). Never store the raw value."""
    return generate_password_hash(password)


def verify_password(stored_hash, password):
    """Constant-time password check through Werkzeug."""
    return check_password_hash(stored_hash, password)


# ------------------------------------------------------------
# OTP and reset tokens
# ------------------------------------------------------------
def generate_otp():
    """Generate a cryptographically secure 6-digit code."""
    return str(secrets.randbelow(10 ** OTP_LENGTH)).zfill(OTP_LENGTH)


def hash_otp(otp):
    """
    Hash an OTP with HMAC-SHA256 and a secret pepper.
    A plain SHA-256 of a 6-digit code is easy to brute-force, so the
    pepper from .env makes an offline attack much harder.
    """
    pepper = os.getenv("OTP_PEPPER", "")
    if not pepper:
        raise RuntimeError("OTP_PEPPER is missing from .env")
    return hmac.new(
        pepper.encode("utf-8"),
        otp.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()


def generate_reset_token():
    """High-entropy token for the password-reset link."""
    return secrets.token_urlsafe(32)


def hash_reset_token(token):
    """SHA-256 is enough for a high-entropy random token."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def safe_compare(left, right):
    """Constant-time comparison for tokens and hashes."""
    if not left or not right:
        return False
    return hmac.compare_digest(str(left), str(right))


# ------------------------------------------------------------
# JWT access and rotating refresh tokens
# ------------------------------------------------------------
ACCESS_TOKEN_SECONDS = 15 * 60
REFRESH_TOKEN_SECONDS = 30 * 24 * 60 * 60


def _jwt_secret():
    secret = (os.getenv("JWT_SECRET") or "").encode("utf-8")
    if len(secret) < 32:
        raise RuntimeError("JWT_SECRET must be at least 32 UTF-8 bytes.")
    return secret


def _base64url_encode(value):
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def _base64url_decode(value):
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]+", value):
        raise ValueError("Invalid base64url value.")
    padding = "=" * (-len(value) % 4)
    return base64.urlsafe_b64decode(value + padding)


def _sign_jwt(claims):
    header = _base64url_encode(
        json.dumps(
            {"alg": "HS256", "typ": "JWT"},
            separators=(",", ":"),
        ).encode("utf-8")
    )
    payload = _base64url_encode(
        json.dumps(claims, separators=(",", ":")).encode("utf-8")
    )
    message = f"{header}.{payload}"
    signature = hmac.new(
        _jwt_secret(),
        message.encode("ascii"),
        hashlib.sha256,
    ).digest()
    return f"{message}.{_base64url_encode(signature)}"


def verify_jwt(token, expected_type):
    """Verify an HS256 token and reject claims for another token type."""
    try:
        header_part, payload_part, signature_part = token.split(".")
        header = json.loads(_base64url_decode(header_part))
        claims = json.loads(_base64url_decode(payload_part))
        if (
            not isinstance(header, dict)
            or header.get("alg") != "HS256"
            or header.get("typ") != "JWT"
            or not isinstance(claims, dict)
            or claims.get("typ") != expected_type
        ):
            return None

        message = f"{header_part}.{payload_part}"
        expected_signature = hmac.new(
            _jwt_secret(),
            message.encode("ascii"),
            hashlib.sha256,
        ).digest()
        actual_signature = _base64url_decode(signature_part)
        if not hmac.compare_digest(actual_signature, expected_signature):
            return None

        for field in ("sub", "sv", "iat", "exp"):
            if not isinstance(claims.get(field), int) or isinstance(
                claims[field], bool
            ):
                return None
        UUID(claims["jti"])
        if expected_type == "refresh":
            UUID(claims["family"])
        elif expected_type == "access":
            UUID(claims["rtj"])
        else:
            return None

        now_seconds = int(now_utc().timestamp())
        if claims["exp"] <= now_seconds or claims["iat"] > now_seconds + 60:
            return None
        return claims
    except (
        AttributeError,
        binascii.Error,
        json.JSONDecodeError,
        TypeError,
        UnicodeDecodeError,
        ValueError,
    ):
        return None


def create_token_pair(user_id, session_version, family_id=None):
    """Create the token response and internal refresh-token metadata."""
    now_seconds = int(now_utc().timestamp())
    actual_family = UUID(str(family_id)) if family_id else uuid4()
    refresh_jti = uuid4()
    refresh_token = _sign_jwt({
        "sub": user_id,
        "sv": session_version,
        "typ": "refresh",
        "jti": str(refresh_jti),
        "family": str(actual_family),
        "iat": now_seconds,
        "exp": now_seconds + REFRESH_TOKEN_SECONDS,
    })
    access_token = _sign_jwt({
        "sub": user_id,
        "sv": session_version,
        "typ": "access",
        "jti": str(uuid4()),
        "rtj": str(refresh_jti),
        "iat": now_seconds,
        "exp": now_seconds + ACCESS_TOKEN_SECONDS,
    })
    return {
        "response": {
            "accessToken": access_token,
            "refreshToken": refresh_token,
            "tokenType": "Bearer",
            "expiresIn": ACCESS_TOKEN_SECONDS,
        },
        "refresh_jti": refresh_jti,
        "family_id": actual_family,
        "refresh_digest": hashlib.sha256(
            refresh_token.encode("utf-8")
        ).hexdigest(),
        "refresh_expires_at": datetime.fromtimestamp(
            now_seconds + REFRESH_TOKEN_SECONDS,
            timezone.utc,
        ),
    }


def authenticate_access_token(token):
    """Return the current active, verified user for a valid access token."""
    claims = verify_jwt(token, "access")
    if claims is None:
        return None
    user = db.query_one(
        """
        SELECT id, role, name, email, session_version, status,
               email_verified_at
        FROM users
        WHERE id = %s
        """,
        (claims["sub"],),
    )
    if (
        not user
        or user["session_version"] != claims["sv"]
        or user["status"] != "active"
        or user["email_verified_at"] is None
    ):
        return None
    user["refresh_jti"] = claims["rtj"]
    return user


def wants_json():
    """API routes return JSON; page routes can redirect or show HTML."""
    return request.path.startswith("/api/")


def login_required(view):
    """Protect routes that need a valid bearer access token."""
    @wraps(view)
    def wrapped(*args, **kwargs):
        user = _authenticated_request_user()
        if not user:
            if wants_json():
                return jsonify({
                    "error": {
                        "code": "UNAUTHORIZED",
                        "message": "Please log in again.",
                    }
                }), 401
            return redirect("/?login=1")
        g.auth_context = {**user, "user_id": user["id"]}
        return view(*args, **kwargs)
    return wrapped


def _authenticated_request_user():
    authorization = request.headers.get("Authorization", "")
    match = re.fullmatch(r"Bearer\s+(.+)", authorization, re.IGNORECASE)
    if not match:
        return None
    return authenticate_access_token(match.group(1).strip())


def admin_required(view):
    """Protect admin routes using the current database role."""
    @wraps(view)
    def wrapped(*args, **kwargs):
        user = _authenticated_request_user()
        if not user:
            if wants_json():
                return jsonify({
                    "error": {
                        "code": "UNAUTHORIZED",
                        "message": "Please log in again.",
                    }
                }), 401
            return redirect("/?login=1")

        if user["role"] != "admin":
            if wants_json():
                return jsonify({
                    "error": {
                        "code": "FORBIDDEN",
                        "message": "You do not have permission.",
                    }
                }), 403
            return "Forbidden", 403

        g.auth_context = {**user, "user_id": user["id"]}
        return view(*args, **kwargs)
    return wrapped


# ------------------------------------------------------------
# Security event logging
# ------------------------------------------------------------
def log_event(event_type, user_id=None, email_tried=None, details=None):
    """
    Append one row to security_events. Logging must never crash the
    login flow, so database errors are printed and swallowed.
    """
    try:
        if email_tried:
            email_tried = email_tried.strip().lower()[:254]
        db.execute(
            """
            INSERT INTO security_events
                (event_type, user_id, email_tried, ip_address, user_agent, details)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            (
                event_type[:40],
                user_id,
                email_tried,
                get_client_ip(),
                get_user_agent(),
                (details or "")[:255],
            ),
        )
    except Exception as exc:
        print(f"[security] could not log event {event_type}: {exc}")


# ------------------------------------------------------------
# Rate limiting
# ------------------------------------------------------------
def is_rate_limited(action, limit, window_seconds, user_id=None):
    """
    Count recent security_events rows for this action.
    By default the count is per IP. Pass user_id to count per account.
    Call this BEFORE log_event() so the current attempt is not counted.
    """
    since = now_utc() - timedelta(seconds=window_seconds)
    if user_id is not None:
        row = db.query_one(
            """
            SELECT COUNT(*) AS total
            FROM security_events
            WHERE event_type = %s AND user_id = %s AND created_at >= %s
            """,
            (action, user_id, since),
        )
    else:
        row = db.query_one(
            """
            SELECT COUNT(*) AS total
            FROM security_events
            WHERE event_type = %s AND ip_address = %s AND created_at >= %s
            """,
            (action, get_client_ip(), since),
        )
    return bool(row and row["total"] >= limit)
