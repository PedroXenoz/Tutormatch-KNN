from io import BytesIO
import uuid
from datetime import timedelta

import pytest

import app as flask_app
import db
from security import hash_password, now_utc


@pytest.fixture
def client():
    return flask_app.app.test_client()


@pytest.fixture
def phase4_accounts():
    subject_id = f"sub_p4_{uuid.uuid4().hex[:12]}"
    db.execute(
        "INSERT INTO subjects (id, name, category) VALUES (%s, %s, %s)",
        (subject_id, "Phase Four Algebra", "Mathematics"),
    )
    emails = []
    user_ids = []

    def create(role):
        email = f"phase4-{uuid.uuid4().hex}@example.test"
        emails.append(email)
        name = f"Phase Four {role.title()}"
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
                name,
                "Phase",
                "Four",
                email,
                hash_password("CorrectPass123"),
                now_utc(),
            ),
        )
        user_ids.append(user_id)
        if role == "admin":
            return {"id": user_id, "email": email, "role": role}

        profile_id = db.execute(
            """
            INSERT INTO profiles
                (user_id, bio, headline, format, area_barangay, area_city,
                 rate_centavos, budget_min_centavos, budget_max_centavos,
                 completeness, onboarding_completed_at)
            VALUES (%s, %s, %s, 'both', 'Del Pilar', 'Cabadbaran City',
                    %s, %s, %s, 100, %s)
            RETURNING id
            """,
            (
                user_id,
                "A complete Phase Four profile for testing requests.",
                f"Phase Four {role}",
                35000 if role == "tutor" else None,
                30000 if role == "student" else None,
                40000 if role == "student" else None,
                now_utc(),
            ),
        )
        db.execute(
            """
            INSERT INTO profile_subjects (profile_id, subject_id, level, kind)
            VALUES (%s, %s, 'senior_high', %s)
            """,
            (profile_id, subject_id, "teach" if role == "tutor" else "need"),
        )
        db.execute(
            """
            INSERT INTO availability_slots
                (profile_id, day_of_week, start_time, end_time)
            VALUES (%s, 2, '18:00', '20:00')
            """,
            (profile_id,),
        )
        return {
            "id": user_id,
            "email": email,
            "role": role,
            "profile_id": profile_id,
        }

    yield {"create": create, "subject_id": subject_id}

    if user_ids:
        placeholders = ", ".join(["%s"] * len(user_ids))
        ids = tuple(user_ids)
        db.execute(
            f"DELETE FROM analytics_events WHERE user_id IN ({placeholders})",
            ids,
        )
        db.execute(
            f"DELETE FROM security_events WHERE user_id IN ({placeholders})",
            ids,
        )
    for email in emails:
        db.execute("DELETE FROM users WHERE email = %s", (email,))
    db.execute("DELETE FROM subjects WHERE id = %s", (subject_id,))


def _login(client, account):
    response = client.post(
        "/api/auth/login",
        json={"email": account["email"], "password": "CorrectPass123"},
    )
    assert response.status_code == 200
    return {"Authorization": f"Bearer {response.get_json()['accessToken']}"}


def _accepted_conversation(client, accounts, subject_id):
    student = accounts["create"]("student")
    tutor = accounts["create"]("tutor")
    student_headers = _login(client, student)
    tutor_headers = _login(client, tutor)
    created = client.post(
        "/api/requests",
        headers=student_headers,
        json={"toUserId": tutor["id"], "subjectId": subject_id},
    )
    assert created.status_code == 201
    request_id = created.get_json()["request"]["id"]
    accepted = client.patch(
        f"/api/requests/{request_id}",
        headers=tutor_headers,
        json={"action": "accept"},
    )
    assert accepted.status_code == 200
    return student, tutor, student_headers, tutor_headers, accepted.get_json()[
        "conversationId"
    ]


def test_request_acceptance_opens_private_conversation(client, phase4_accounts):
    student = phase4_accounts["create"]("student")
    tutor = phase4_accounts["create"]("tutor")
    student_headers = _login(client, student)
    tutor_headers = _login(client, tutor)

    created = client.post(
        "/api/requests",
        headers=student_headers,
        json={
            "toUserId": tutor["id"],
            "subjectId": phase4_accounts["subject_id"],
            "message": "Could we work on algebra?",
        },
    )

    assert created.status_code == 201
    request_id = created.get_json()["request"]["id"]
    incoming = client.get(
        "/api/requests?box=incoming&status=pending",
        headers=tutor_headers,
    )
    assert incoming.status_code == 200
    assert incoming.get_json()["total"] == 1
    request_notifications = client.get(
        "/api/notifications?unread=true",
        headers=tutor_headers,
    )
    assert request_notifications.get_json()["notifications"][0]["type"] == (
        "request_received"
    )

    accepted = client.patch(
        f"/api/requests/{request_id}",
        headers=tutor_headers,
        json={"action": "accept"},
    )

    assert accepted.status_code == 200
    conversation_id = accepted.get_json()["conversationId"]
    details = client.get(
        f"/api/conversations/{conversation_id}",
        headers=student_headers,
    )
    conversation = details.get_json()["conversation"]
    assert conversation["status"] == "active"
    assert conversation["readOnly"] is False
    assert len(conversation["participants"]) == 2
    assert client.get(
        "/api/notifications?unread=true",
        headers=tutor_headers,
    ).get_json()["unreadCount"] == 0
    messages = client.get(
        f"/api/conversations/{conversation_id}/messages",
        headers=student_headers,
    )
    assert [message["type"] for message in messages.get_json()["messages"]] == [
        "system"
    ]


def test_message_limit_rate_limit_and_read_markers(client, phase4_accounts):
    student, tutor, student_headers, tutor_headers, conversation_id = (
        _accepted_conversation(
            client,
            phase4_accounts,
            phase4_accounts["subject_id"],
        )
    )

    too_long = client.post(
        f"/api/conversations/{conversation_id}/messages",
        headers=student_headers,
        json={"body": "x" * 2001},
    )
    assert too_long.status_code == 400

    for index in range(30):
        sent = client.post(
            f"/api/conversations/{conversation_id}/messages",
            headers=student_headers,
            json={"body": f"message {index}"},
        )
        assert sent.status_code == 201
    limited = client.post(
        f"/api/conversations/{conversation_id}/messages",
        headers=student_headers,
        json={"body": "rate limited"},
    )
    assert limited.status_code == 429
    unread_notifications = client.get(
        "/api/notifications?unread=true&limit=50",
        headers=tutor_headers,
    ).get_json()
    assert unread_notifications["unreadCount"] == 30
    assert len(unread_notifications["notifications"]) == 30

    before_read = client.get(
        "/api/conversations",
        headers=tutor_headers,
    ).get_json()["conversations"][0]
    assert before_read["unreadCount"] == 30
    latest = client.get(
        f"/api/conversations/{conversation_id}/messages?limit=1",
        headers=tutor_headers,
    ).get_json()["messages"][-1]
    read = client.patch(
        f"/api/conversations/{conversation_id}/read",
        headers=tutor_headers,
        json={"lastMessageId": latest["id"]},
    )
    assert read.status_code == 204
    after_read = client.get(
        "/api/conversations",
        headers=tutor_headers,
    ).get_json()["conversations"][0]
    assert after_read["unreadCount"] == 0
    assert db.query_one(
        "SELECT read_at FROM messages WHERE id = %s",
        (latest["id"],),
    )["read_at"] is not None
    assert db.query_one(
        """
        SELECT COUNT(*) AS total
        FROM notifications
        WHERE user_id = %s AND type = 'message_received' AND read_at IS NULL
        """,
        (tutor["id"],),
    )["total"] == 0
    assert client.get(
        "/api/notifications?unread=true",
        headers=tutor_headers,
    ).get_json()["unreadCount"] == 0


def test_session_proposal_enforces_transitions_and_pending_limit(
    client,
    phase4_accounts,
):
    student, tutor, student_headers, tutor_headers, conversation_id = (
        _accepted_conversation(
            client,
            phase4_accounts,
            phase4_accounts["subject_id"],
        )
    )
    starts_at = (now_utc() + timedelta(days=2)).isoformat()
    proposal = {
        "conversationId": conversation_id,
        "startsAt": starts_at,
        "durationMins": 60,
        "format": "online",
    }

    created = client.post("/api/sessions", headers=student_headers, json=proposal)
    assert created.status_code == 201
    session_id = created.get_json()["session"]["id"]
    duplicate = client.post("/api/sessions", headers=student_headers, json=proposal)
    assert duplicate.status_code == 409
    proposer_accept = client.patch(
        f"/api/sessions/{session_id}",
        headers=student_headers,
        json={"action": "accept"},
    )
    assert proposer_accept.status_code == 403

    accepted = client.patch(
        f"/api/sessions/{session_id}",
        headers=tutor_headers,
        json={"action": "accept"},
    )
    assert accepted.status_code == 200
    assert accepted.get_json()["session"]["status"] == "accepted"
    completed = client.patch(
        f"/api/sessions/{session_id}",
        headers=student_headers,
        json={"action": "complete"},
    )
    assert completed.status_code == 200
    assert completed.get_json()["session"]["status"] == "completed"


def test_report_and_block_apply_together_and_cancel_pending_requests(
    client,
    phase4_accounts,
):
    student, tutor, student_headers, tutor_headers, conversation_id = (
        _accepted_conversation(
            client,
            phase4_accounts,
            phase4_accounts["subject_id"],
        )
    )
    pending = client.post(
        "/api/requests",
        headers=student_headers,
        json={
            "toUserId": tutor["id"],
            "subjectId": phase4_accounts["subject_id"],
        },
    )
    assert pending.status_code == 201
    pending_id = pending.get_json()["request"]["id"]
    invalid_block = client.post(
        "/api/reports",
        headers=student_headers,
        json={
            "reportedUserId": tutor["id"],
            "conversationId": conversation_id,
            "reason": "harassment",
            "block": "true",
        },
    )
    assert invalid_block.status_code == 400

    report = client.post(
        "/api/reports",
        headers=student_headers,
        json={
            "reportedUserId": tutor["id"],
            "conversationId": conversation_id,
            "reason": "harassment",
            "block": True,
        },
    )

    assert report.status_code == 201
    assert report.get_json()["status"] == "open"
    assert db.query_one(
        "SELECT status FROM conversations WHERE id = %s",
        (conversation_id,),
    )["status"] == "blocked"
    assert db.query_one(
        "SELECT status FROM match_requests WHERE id = %s",
        (pending_id,),
    )["status"] == "cancelled"
    assert db.query_one(
        "SELECT COUNT(*) AS total FROM blocks WHERE blocker_id = %s AND blocked_id = %s",
        (student["id"], tutor["id"]),
    )["total"] == 1
    blocked_message = client.post(
        f"/api/conversations/{conversation_id}/messages",
        headers=student_headers,
        json={"body": "This must not be sent."},
    )
    assert blocked_message.status_code == 403


def test_report_and_block_roll_back_together_on_failure(
    client,
    monkeypatch,
    phase4_accounts,
):
    student, tutor, student_headers, _, conversation_id = _accepted_conversation(
        client,
        phase4_accounts,
        phase4_accounts["subject_id"],
    )
    pending = client.post(
        "/api/requests",
        headers=student_headers,
        json={
            "toUserId": tutor["id"],
            "subjectId": phase4_accounts["subject_id"],
        },
    )
    pending_id = pending.get_json()["request"]["id"]
    insert_event = flask_app._insert_analytics_event

    def fail_report_event(cursor, name, payload, user_id):
        if name == "report_submitted":
            raise RuntimeError("force transaction rollback")
        return insert_event(cursor, name, payload, user_id)

    monkeypatch.setattr(flask_app, "_insert_analytics_event", fail_report_event)
    response = client.post(
        "/api/reports",
        headers=student_headers,
        json={
            "reportedUserId": tutor["id"],
            "conversationId": conversation_id,
            "reason": "harassment",
            "block": True,
        },
    )

    assert response.status_code == 500
    assert db.query_one(
        "SELECT COUNT(*) AS total FROM reports WHERE reporter_id = %s",
        (student["id"],),
    )["total"] == 0
    assert db.query_one(
        "SELECT COUNT(*) AS total FROM blocks WHERE blocker_id = %s AND blocked_id = %s",
        (student["id"], tutor["id"]),
    )["total"] == 0
    assert db.query_one(
        "SELECT status FROM conversations WHERE id = %s",
        (conversation_id,),
    )["status"] == "active"
    assert db.query_one(
        "SELECT status FROM match_requests WHERE id = %s",
        (pending_id,),
    )["status"] == "pending"


def test_report_photos_are_private_and_visible_to_admin(
    client,
    monkeypatch,
    phase4_accounts,
    tmp_path,
):
    student = phase4_accounts["create"]("student")
    tutor = phase4_accounts["create"]("tutor")
    admin = phase4_accounts["create"]("admin")
    student_headers = _login(client, student)
    admin_headers = _login(client, admin)
    photo = b"\x89PNG\r\n\x1a\nevidence"
    monkeypatch.setitem(
        flask_app.app.config,
        "REPORT_STORAGE_DIR",
        str(tmp_path),
    )

    created = client.post(
        "/api/reports",
        headers=student_headers,
        data={
            "reportedUserId": str(tutor["id"]),
            "reason": "harassment",
            "details": "Evidence attached.",
            "photos": (BytesIO(photo), "evidence.png"),
        },
        content_type="multipart/form-data",
    )

    assert created.status_code == 201
    report_id = created.get_json()["reportId"]
    assert created.get_json()["evidenceCount"] == 1
    listed = client.get(
        "/api/admin/reports?status=open",
        headers=admin_headers,
    )
    assert listed.status_code == 200
    report = next(
        item for item in listed.get_json()["items"]
        if item["id"] == report_id
    )
    evidence = report["evidence"][0]
    assert evidence["content_type"] == "image/png"
    assert evidence["file_size_bytes"] == len(photo)

    private_path = (
        f"/api/admin/reports/{report_id}/evidence/{evidence['id']}"
    )
    denied = client.get(private_path, headers=student_headers)
    assert denied.status_code == 403
    downloaded = client.get(private_path, headers=admin_headers)
    assert downloaded.status_code == 200
    assert downloaded.data == photo
    downloaded.close()

    assert len(list(tmp_path.iterdir())) == 1
    deleted = client.delete(
        f"/api/admin/users/{tutor['id']}",
        headers=admin_headers,
        json={"reason": "Confirmed removal of the test account."},
    )
    assert deleted.status_code == 200
    assert list(tmp_path.iterdir()) == []
    db.execute(
        "DELETE FROM admin_audit_log WHERE admin_id = %s",
        (admin["id"],),
    )


def test_admin_can_delete_user_and_cascades_profile_data(
    client,
    phase4_accounts,
):
    student = phase4_accounts["create"]("student")
    admin = phase4_accounts["create"]("admin")
    admin_headers = _login(client, admin)

    response = client.delete(
        f"/api/admin/users/{student['id']}",
        headers=admin_headers,
        json={"reason": "Duplicate account confirmed by account owner."},
    )

    assert response.status_code == 200
    assert response.get_json() == {"ok": True}
    assert db.query_one(
        "SELECT id FROM users WHERE id = %s",
        (student["id"],),
    ) is None
    assert db.query_one(
        "SELECT id FROM profiles WHERE user_id = %s",
        (student["id"],),
    ) is None
    audit = db.query_one(
        """
        SELECT action, target_id, reason
        FROM admin_audit_log
        WHERE action = 'user.delete' AND target_id = %s
        ORDER BY id DESC LIMIT 1
        """,
        (str(student["id"]),),
    )
    assert audit == {
        "action": "user.delete",
        "target_id": str(student["id"]),
        "reason": "Duplicate account confirmed by account owner.",
    }
    db.execute(
        "DELETE FROM admin_audit_log WHERE admin_id = %s",
        (admin["id"],),
    )


def test_admin_cannot_delete_admin_account(client, phase4_accounts):
    admin = phase4_accounts["create"]("admin")
    another_admin = phase4_accounts["create"]("admin")
    admin_headers = _login(client, admin)

    response = client.delete(
        f"/api/admin/users/{another_admin['id']}",
        headers=admin_headers,
        json={"reason": "Test deletion of an admin."},
    )

    assert response.status_code == 403
    assert db.query_one(
        "SELECT id FROM users WHERE id = %s",
        (another_admin["id"],),
    ) is not None


def test_report_rejects_oversized_and_non_image_photos(
    client,
    phase4_accounts,
):
    student = phase4_accounts["create"]("student")
    tutor = phase4_accounts["create"]("tutor")
    headers = _login(client, student)
    form = {
        "reportedUserId": str(tutor["id"]),
        "reason": "other",
    }

    oversized = client.post(
        "/api/reports",
        headers=headers,
        data={
            **form,
            "photos": (BytesIO(b"\x89PNG\r\n\x1a\n" + b"x" * (5 * 1024 * 1024)), "large.png"),
        },
        content_type="multipart/form-data",
    )
    assert oversized.status_code == 400
    assert "photos" in oversized.get_json()["error"]["fields"]

    invalid = client.post(
        "/api/reports",
        headers=headers,
        data={
            **form,
            "photos": (BytesIO(b"not an image"), "notes.png"),
        },
        content_type="multipart/form-data",
    )
    assert invalid.status_code == 400
    assert "photos" in invalid.get_json()["error"]["fields"]


def test_analytics_filters_sensitive_payload_and_requires_admin(
    client,
    phase4_accounts,
):
    student = phase4_accounts["create"]("student")
    admin = phase4_accounts["create"]("admin")
    student_headers = _login(client, student)
    admin_headers = _login(client, admin)

    invalid_payload = client.post(
        "/api/events",
        headers=student_headers,
        json={"name": "search_submitted", "payload": []},
    )
    assert invalid_payload.status_code == 400
    tracked = client.post(
        "/api/events",
        headers=student_headers,
        json={
            "name": "search_submitted",
            "payload": {
                "subjectId": "sub_calculus",
                "name": "Private Name",
                "phone": "+1 555 123 4567",
                "email": "private@example.test",
                "query": "contact private@example.test",
            },
        },
    )
    assert tracked.status_code == 204
    stored = db.query_one(
        """
        SELECT payload
        FROM analytics_events
        WHERE user_id = %s AND name = 'search_submitted'
        ORDER BY id DESC
        LIMIT 1
        """,
        (student["id"],),
    )
    assert stored["payload"] == {"subjectId": "sub_calculus"}
    assert client.get("/api/analytics/summary", headers=student_headers).status_code == 403
    summary = client.get("/api/analytics/summary", headers=admin_headers)
    assert summary.status_code == 200
    assert {
        "requests",
        "sessions",
        "reports",
        "messages",
        "analyticsEventsLast30Days",
    }.issubset(summary.get_json())


def test_analytics_payload_sanitizer_removes_sensitive_text():
    cleaned = flask_app._clean_analytics_payload(
        {
            "subjectId": "sub_calculus",
            "email": "private@example.test",
            "profile": {"first_name": "Private Name"},
            "query": "Contact private@example.test",
            "phoneText": "Call +1 555 123 4567",
            "notFinite": float("inf"),
        }
    )

    assert cleaned == {"subjectId": "sub_calculus", "profile": {}}
