# ============================================================
# mailer.py — email helpers
#
# Delivery modes (when MAIL_DEV_MODE=false):
#   1. Brevo HTTPS API (set BREVO_API_KEY + MAIL_FROM_EMAIL or MAIL_USERNAME)
#   2. Resend HTTPS API (set RESEND_API_KEY + MAIL_FROM_EMAIL)
#   3. Gmail SMTP fallback (smtp.gmail.com, port 587, STARTTLS)
#
# Use Brevo or Resend on hosting tiers that block outbound SMTP
# ports (such as Render free web services).
#
# MAIL_DEV_MODE=true is the safe demo mode: nothing is sent,
# the message is printed and appended to outbox.log.
# If the credentials are missing or delivery fails, mailer.py
# also falls back to outbox.log so auth never crashes.
# ============================================================

import json
import os
import smtplib
import ssl
import urllib.error
import urllib.request
from datetime import datetime
from email.message import EmailMessage
from email.utils import formataddr, formatdate, make_msgid
from html import escape
from pathlib import Path

from dotenv import load_dotenv

from flask import current_app
from flask_mail import Mail

# Load .env here too. mailer must not depend on another module
# importing dotenv first, or MAIL_DEV_MODE silently stays at its
# default (true) and real email is never attempted.
load_dotenv(Path(__file__).resolve().parent / ".env")

mail = Mail()

OUTBOX_PATH = Path(__file__).resolve().parent / "outbox.log"


def _env_bool(name, default=False):
    value = os.getenv(name, str(default)).strip().lower()
    return value in ("1", "true", "yes", "on")


def init_mail(app):
    """Load SMTP settings from .env and attach Flask-Mail."""
    app.config.update(
        MAIL_SERVER=os.getenv("MAIL_SERVER", "smtp.gmail.com"),
        MAIL_PORT=int(os.getenv("MAIL_PORT", "587")),
        MAIL_USE_TLS=_env_bool("MAIL_USE_TLS", True),
        MAIL_USE_SSL=_env_bool("MAIL_USE_SSL", False),
        MAIL_USERNAME=os.getenv("MAIL_USERNAME") or None,
        MAIL_PASSWORD=os.getenv("MAIL_PASSWORD") or None,
        MAIL_DEFAULT_SENDER=os.getenv(
            "MAIL_DEFAULT_SENDER",
            "TutorMatch <no-reply@example.test>",
        ),
    )
    mail.init_app(app)


def _write_to_outbox(subject, recipient, body):
    """Print and save a readable copy for the live demo."""
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    block = (
        "\n" + "=" * 70 + "\n"
        f"[{stamp}] TO: {recipient}\n"
        f"SUBJECT: {subject}\n"
        + "-" * 70 + "\n"
        f"{body}\n"
        + "=" * 70 + "\n"
    )
    print(block)
    with OUTBOX_PATH.open("a", encoding="utf-8") as file:
        file.write(block)


def _smtp_settings():
    """Read the Gmail SMTP settings from .env."""
    raw_port = (os.getenv("MAIL_PORT") or "587").strip()
    try:
        port = int(raw_port)
    except ValueError:
        port = 587
    return {
        "server": (os.getenv("MAIL_SERVER") or "smtp.gmail.com").strip(),
        "port": port,
        "use_tls": _env_bool("MAIL_USE_TLS", True),
        "use_ssl": _env_bool("MAIL_USE_SSL", False),
        "username": (os.getenv("MAIL_USERNAME") or "").strip(),
        # Gmail shows App Passwords in 4 groups of 4; the spaces are
        # not part of the password, so remove them if they were pasted.
        "password": (os.getenv("MAIL_PASSWORD") or "").replace(" ", "").strip(),
        "sender_name": (os.getenv("MAIL_SENDER_NAME") or "TutorMatch").strip(),
    }


def _send_via_smtp(subject, recipient, body, html_body=None):
    """Send one message through Gmail SMTP."""
    settings = _smtp_settings()

    if not settings["username"]:
        raise RuntimeError(
            "MAIL_USERNAME is empty in .env. Put your Gmail address there."
        )
    if not settings["password"]:
        raise RuntimeError(
            "MAIL_PASSWORD is empty in .env. Put your Gmail App Password there."
        )

    message = EmailMessage()
    message["Subject"] = subject
    message["From"] = formataddr((settings["sender_name"], settings["username"]))
    message["To"] = recipient
    # A Date and Message-ID header make the message look like a normal
    # mail client sent it, which lowers the chance of a spam filter hit.
    message["Date"] = formatdate(localtime=True)
    message["Message-ID"] = make_msgid()
    message.set_content(body)
    if html_body:
        message.add_alternative(html_body, subtype="html")

    if settings["use_ssl"]:
        context = ssl.create_default_context()
        with smtplib.SMTP_SSL(
            settings["server"],
            settings["port"],
            timeout=20,
            context=context,
        ) as smtp:
            smtp.login(settings["username"], settings["password"])
            smtp.send_message(message)
        return

    with smtplib.SMTP(settings["server"], settings["port"], timeout=20) as smtp:
        smtp.ehlo()
        if settings["use_tls"]:
            smtp.starttls(context=ssl.create_default_context())
            smtp.ehlo()
        smtp.login(settings["username"], settings["password"])
        smtp.send_message(message)


def _sender_identity(default_email=""):
    """Resolve the sender name and email address from environment variables."""
    sender_name = (os.getenv("MAIL_SENDER_NAME") or "TutorMatch").strip()
    sender_email = (
        os.getenv("MAIL_FROM_EMAIL")
        or os.getenv("MAIL_USERNAME")
        or default_email
    ).strip()
    return sender_name, sender_email


def _post_json(url, headers, payload):
    """POST a JSON payload over HTTPS and surface HTTP error bodies clearly."""
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        method="POST",
        headers={
            "Accept": "application/json",
            "Content-Type": "application/json",
            "User-Agent": "TutorMatch/1.0",
            **headers,
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            response.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace").strip()
        raise RuntimeError(
            f"HTTP {exc.code} from {url}: {detail or exc.reason}"
        ) from exc


def _send_via_brevo(api_key, subject, recipient, body, html_body=None):
    """Send one message through Brevo's HTTPS transactional email API."""
    sender_name, sender_email = _sender_identity()
    if not sender_email:
        raise RuntimeError(
            "MAIL_FROM_EMAIL (or MAIL_USERNAME) is empty for Brevo delivery."
        )
    payload = {
        "sender": {"name": sender_name, "email": sender_email},
        "to": [{"email": recipient}],
        "subject": subject,
        "textContent": body,
    }
    if html_body:
        payload["htmlContent"] = html_body
    _post_json(
        "https://api.brevo.com/v3/smtp/email",
        {"api-key": api_key},
        payload,
    )


def _send_via_resend(api_key, subject, recipient, body, html_body=None):
    """Send one message through Resend's HTTPS email API."""
    sender_name, sender_email = _sender_identity(
        default_email="onboarding@resend.dev"
    )
    payload = {
        "from": formataddr((sender_name, sender_email)),
        "to": [recipient],
        "subject": subject,
        "text": body,
    }
    if html_body:
        payload["html"] = html_body
    _post_json(
        "https://api.resend.com/emails",
        {"Authorization": f"Bearer {api_key}"},
        payload,
    )


def _transport_label():
    """Return the active delivery transport label for diagnostics."""
    if (os.getenv("BREVO_API_KEY") or "").strip():
        return "Brevo HTTPS API"
    if (os.getenv("RESEND_API_KEY") or "").strip():
        return "Resend HTTPS API"
    settings = _smtp_settings()
    return f"{settings['server']}:{settings['port']}"


def _send_live_email(subject, recipient, body, html_body=None):
    """Send via configured HTTPS API provider, falling back to SMTP."""
    brevo_key = (os.getenv("BREVO_API_KEY") or "").strip()
    if brevo_key:
        _send_via_brevo(brevo_key, subject, recipient, body, html_body)
        return

    resend_key = (os.getenv("RESEND_API_KEY") or "").strip()
    if resend_key:
        _send_via_resend(resend_key, subject, recipient, body, html_body)
        return

    _send_via_smtp(subject, recipient, body, html_body)


def send_email(subject, recipient, body, html_body=None):
    """
    Send one email.
    Returns True on success, False on failure. A mail failure must
    never crash login or registration.

    When MAIL_DEV_MODE=false, uses BREVO_API_KEY, RESEND_API_KEY, or
    Gmail SMTP. If dev mode is on, credentials are missing, or sending
    fails, the same message is written to outbox.log so auth continues.
    """
    if _env_bool("MAIL_DEV_MODE", True):
        try:
            _write_to_outbox(subject, recipient, body)
        except Exception as exc:
            # A read-only folder or locked file must not break auth.
            current_app.logger.error("Outbox write failed: %s", exc)
        return True

    try:
        _send_live_email(subject, recipient, body, html_body)
        return True
    except Exception as exc:
        # Do not leak provider details to the browser, but make the
        # terminal reason obvious for the developer.
        current_app.logger.error("Email send failed: %s", exc)
        print(
            f"[mailer] Email to {recipient} failed via {_transport_label()}: {exc}",
            flush=True,
        )
        print("[mailer] Falling back to outbox.log.", flush=True)
        try:
            _write_to_outbox(subject, recipient, body)
        except Exception as outbox_exc:
            current_app.logger.error("Outbox write failed: %s", outbox_exc)
        return False


def send_otp_email(recipient, name, otp, expires_minutes):
    """Email the 6-digit verification code."""
    subject = "Your TutorMatch verification code"
    body = (
        f"Hi {name},\n\n"
        f"Your TutorMatch verification code is:\n\n"
        f"    {otp}\n\n"
        f"This code is valid for {expires_minutes} minutes and can be used once.\n"
        f"If you did not create a TutorMatch account, you can ignore this email.\n"
    )
    html_body = f"""\
<html>
  <body style="margin:0;background:#f6f1e7;padding:24px;font-family:Arial,Helvetica,sans-serif;color:#2f2a24;">
    <div style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e8dfd0;border-radius:16px;padding:32px;">
      <p style="margin:0 0 8px;font-size:13px;letter-spacing:2px;text-transform:uppercase;color:#c96b1f;">TutorMatch</p>
      <h1 style="margin:0 0 16px;font-size:22px;">Verify your email</h1>
      <p style="margin:0 0 8px;">Hi {escape(name)},</p>
      <p style="margin:0 0 20px;">Use this code to finish creating your account:</p>
      <p style="margin:0 0 20px;padding:16px;border-radius:12px;background:#fdf3e6;text-align:center;font-size:32px;font-weight:bold;letter-spacing:8px;color:#2f2a24;">{escape(otp)}</p>
      <p style="margin:0 0 8px;">This code is valid for {expires_minutes} minutes and can be used once.</p>
      <p style="margin:0;color:#6b6258;font-size:13px;">If you did not create a TutorMatch account, you can ignore this email.</p>
    </div>
  </body>
</html>
"""
    return send_email(subject, recipient, body, html_body)


def send_reset_email(recipient, name, reset_url, expires_minutes):
    """Email the single-use password-reset link."""
    subject = "TutorMatch: reset your password"
    body = (
        f"Hi {name},\n\n"
        f"Use this link to choose a new password:\n\n"
        f"{reset_url}\n\n"
        f"The link expires in {expires_minutes} minutes and can be used once.\n"
        f"If you did not request this, ignore this email. Your password is unchanged.\n"
    )
    html_body = f"""\
<html>
  <body style="margin:0;background:#f6f1e7;padding:24px;font-family:Arial,Helvetica,sans-serif;color:#2f2a24;">
    <div style="max-width:480px;margin:0 auto;background:#ffffff;border:1px solid #e8dfd0;border-radius:16px;padding:32px;">
      <p style="margin:0 0 8px;font-size:13px;letter-spacing:2px;text-transform:uppercase;color:#c96b1f;">TutorMatch</p>
      <h1 style="margin:0 0 16px;font-size:22px;">Reset your password</h1>
      <p style="margin:0 0 8px;">Hi {escape(name)},</p>
      <p style="margin:0 0 20px;">Click the button below to choose a new password.</p>
      <p style="margin:0 0 20px;">
        <a href="{escape(reset_url, quote=True)}"
           style="display:inline-block;background:#c96b1f;color:#ffffff;text-decoration:none;padding:12px 22px;border-radius:10px;font-weight:bold;">Choose a new password</a>
      </p>
      <p style="margin:0 0 8px;font-size:13px;color:#6b6258;word-break:break-all;">Or paste this link: {escape(reset_url)}</p>
      <p style="margin:0;color:#6b6258;font-size:13px;">The link expires in {expires_minutes} minutes and can be used once. If you did not request this, ignore this email. Your password is unchanged.</p>
    </div>
  </body>
</html>
"""
    return send_email(subject, recipient, body, html_body)


def send_security_alert(recipient, name, event_label, ip_address, user_agent, when):
    """Send one of the security alerts: lockout, new login, password change."""
    subject = f"TutorMatch security alert: {event_label}"
    body = (
        f"Hi {name},\n\n"
        f"Security event: {event_label}\n"
        f"Time (UTC): {when}\n"
        f"IP address: {ip_address}\n"
        f"Browser: {user_agent or 'Unknown'}\n\n"
        f"If this was you, no action is needed.\n"
        f"If this was not you, reset your password immediately and contact support.\n"
    )
    return send_email(subject, recipient, body)
