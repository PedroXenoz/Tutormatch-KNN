import json
import urllib.error
import urllib.request

import app as flask_app
import mailer


def test_send_email_uses_brevo_https_api_when_configured(monkeypatch, tmp_path):
    calls = []

    class FakeResponse:
        def __enter__(self):
            return self

        def __exit__(self, _exc_type, _exc_value, _traceback):
            return False

        def read(self):
            return b'{"messageId":"123"}'

    def fake_urlopen(req, timeout=0):
        calls.append({
            "url": req.full_url,
            "headers": {k.lower(): v for k, v in req.header_items()},
            "payload": json.loads(req.data.decode("utf-8")),
            "timeout": timeout,
        })
        return FakeResponse()

    monkeypatch.setenv("MAIL_DEV_MODE", "false")
    monkeypatch.setenv("BREVO_API_KEY", "xkeysib-test-key")
    monkeypatch.delenv("RESEND_API_KEY", raising=False)
    monkeypatch.setenv("MAIL_FROM_EMAIL", "sender@example.test")
    monkeypatch.setenv("MAIL_SENDER_NAME", "TutorMatch")
    monkeypatch.setattr(mailer, "OUTBOX_PATH", tmp_path / "outbox.log")
    monkeypatch.setattr(urllib.request, "urlopen", fake_urlopen)

    with flask_app.app.app_context():
        sent = mailer.send_otp_email(
            "student@example.test",
            "Student",
            "123456",
            5,
        )

    assert sent is True
    assert len(calls) == 1
    assert calls[0]["url"] == "https://api.brevo.com/v3/smtp/email"
    assert calls[0]["headers"]["api-key"] == "xkeysib-test-key"
    assert calls[0]["payload"]["sender"] == {
        "name": "TutorMatch",
        "email": "sender@example.test",
    }
    assert calls[0]["payload"]["to"] == [{"email": "student@example.test"}]
    assert "123456" in calls[0]["payload"]["textContent"]
    assert "123456" in calls[0]["payload"]["htmlContent"]


def test_send_email_uses_resend_https_api_when_configured(monkeypatch, tmp_path):
    calls = []

    class FakeResponse:
        def __enter__(self):
            return self

        def __exit__(self, _exc_type, _exc_value, _traceback):
            return False

        def read(self):
            return b'{"id":"re_123"}'

    def fake_urlopen(req, timeout=0):
        calls.append({
            "url": req.full_url,
            "headers": {k.lower(): v for k, v in req.header_items()},
            "payload": json.loads(req.data.decode("utf-8")),
        })
        return FakeResponse()

    monkeypatch.setenv("MAIL_DEV_MODE", "false")
    monkeypatch.delenv("BREVO_API_KEY", raising=False)
    monkeypatch.setenv("RESEND_API_KEY", "re_test_key")
    monkeypatch.setenv("MAIL_FROM_EMAIL", "no-reply@example.test")
    monkeypatch.setenv("MAIL_SENDER_NAME", "TutorMatch")
    monkeypatch.setattr(mailer, "OUTBOX_PATH", tmp_path / "outbox.log")
    monkeypatch.setattr(urllib.request, "urlopen", fake_urlopen)

    with flask_app.app.app_context():
        sent = mailer.send_email("Hello", "student@example.test", "Body text")

    assert sent is True
    assert len(calls) == 1
    assert calls[0]["url"] == "https://api.resend.com/emails"
    assert calls[0]["headers"]["authorization"] == "Bearer re_test_key"
    assert calls[0]["payload"]["from"] == "TutorMatch <no-reply@example.test>"
    assert calls[0]["payload"]["to"] == ["student@example.test"]
    assert calls[0]["payload"]["text"] == "Body text"


def test_https_email_failure_falls_back_to_outbox_without_crashing(
    monkeypatch, tmp_path
):
    outbox_path = tmp_path / "outbox.log"

    def fail_urlopen(req, timeout=0):
        raise urllib.error.URLError("network down")

    monkeypatch.setenv("MAIL_DEV_MODE", "false")
    monkeypatch.setenv("BREVO_API_KEY", "xkeysib-test-key")
    monkeypatch.setenv("MAIL_FROM_EMAIL", "sender@example.test")
    monkeypatch.setattr(mailer, "OUTBOX_PATH", outbox_path)
    monkeypatch.setattr(urllib.request, "urlopen", fail_urlopen)

    with flask_app.app.app_context():
        sent = mailer.send_otp_email(
            "student@example.test",
            "Student",
            "654321",
            5,
        )

    assert sent is False
    assert outbox_path.exists()
    assert "654321" in outbox_path.read_text(encoding="utf-8")
