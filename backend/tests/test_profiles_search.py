from contextlib import contextmanager
import io
import uuid

import pytest
from psycopg.types.json import Jsonb

import app as flask_app
import db
from security import hash_password, now_utc


_PNG = b"\x89PNG\r\n\x1a\n"


def _mock_search_impression_store(monkeypatch):
    inserts = []

    class Cursor:
        def __enter__(self):
            return self

        def __exit__(self, _exc_type, _exc_value, _traceback):
            return False

        def execute(self, sql, params):
            inserts.append((sql, params))

        def fetchone(self):
            return {"id": len(inserts)}

    class Connection:
        def cursor(self):
            return Cursor()

    @contextmanager
    def transaction():
        yield Connection()

    monkeypatch.setattr(db, "transaction", transaction)
    return inserts


@pytest.fixture
def client():
    return flask_app.app.test_client()


@pytest.fixture
def phase3_profiles():
    subject_id = f"sub_p3_{uuid.uuid4().hex[:12]}"
    db.execute(
        "INSERT INTO subjects (id, name, category) VALUES (%s, %s, %s)",
        (subject_id, "Calculus Phase Three", "Mathematics"),
    )
    emails = []
    user_ids = []

    def create(role):
        email = f"phase3-{uuid.uuid4().hex}@example.test"
        emails.append(email)
        name = "Phase Three Student" if role == "student" else "Phase Three Tutor"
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
                "Three",
                email,
                hash_password("CorrectPass123"),
                now_utc(),
            ),
        )
        user_ids.append(user_id)
        profile_id = db.execute(
            """
            INSERT INTO profiles
                (user_id, bio, headline, format, area_barangay, area_city,
                 rate_centavos, budget_min_centavos, budget_max_centavos,
                 style_tags, goal_tags, completeness, onboarding_completed_at,
                 phone, address_line, show_phone, show_address)
            VALUES (%s, %s, %s, 'both', 'Del Pilar', 'Cabadbaran City',
                    %s, %s, %s, %s, %s, 100, %s,
                    '+1 (415) 555-0138', 'Private address', TRUE, TRUE)
            RETURNING id
            """,
            (
                user_id,
                "A complete profile with enough biography text.",
                "Phase Three tutor" if role == "tutor" else "Phase Three student",
                35000 if role == "tutor" else None,
                30000 if role == "student" else None,
                40000 if role == "student" else None,
                Jsonb(["visual", "discussion"]),
                Jsonb(["exam_prep", "grades"]),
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
            "profile_id": profile_id,
            "email": email,
            "role": role,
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


def _auth_headers(client, email):
    response = client.post(
        "/api/auth/login",
        json={"email": email, "password": "CorrectPass123"},
    )
    assert response.status_code == 200
    return {"Authorization": f"Bearer {response.get_json()['accessToken']}"}


def test_subject_search_is_case_insensitive(client, phase3_profiles):
    response = client.get("/api/subjects?q=CALC")

    assert response.status_code == 200
    subjects = response.get_json()["subjects"]
    assert any(subject["id"] == phase3_profiles["subject_id"] for subject in subjects)


def test_profile_contract_validation_and_completeness(
    client,
    phase3_profiles,
):
    user = phase3_profiles["create"]("student")
    headers = _auth_headers(client, user["email"])

    profile_response = client.get("/api/me/profile", headers=headers)
    assert profile_response.status_code == 200
    profile = profile_response.get_json()["profile"]
    assert profile["userId"] == user["id"]
    assert profile["completeness"] == 90
    assert profile["requiredComplete"] is True
    assert profile["subjects"][0]["id"] == phase3_profiles["subject_id"]

    invalid = client.patch(
        "/api/me/profile",
        headers=headers,
        json={
            "showPhone": "false",
            "rateCentavos": 1234.0,
            "availability": [
                {"day": "tue", "start": "18:00", "end": "20:00"},
                {"day": "tue", "start": "19:30", "end": "21:00"},
            ],
        },
    )
    assert invalid.status_code == 400
    fields = invalid.get_json()["error"]["fields"]
    assert fields["showPhone"] == "Choose a valid visibility option."
    assert fields["rate"] == "Enter a whole number."
    assert fields["availability"] == "Availability slots cannot overlap."

    not_a_boolean = client.patch(
        "/api/me/profile",
        headers=headers,
        json={"onboardingCompleted": "false"},
    )
    assert not_a_boolean.status_code == 200
    assert not_a_boolean.get_json()["profile"]["onboardingCompleted"] is True

    unsupported_area = client.patch(
        "/api/me/profile",
        headers=headers,
        json={"area": {"barangay": "Butuan", "city": "Cabadbaran City"}},
    )
    assert unsupported_area.status_code == 400
    assert "Cabadbaran City" in unsupported_area.get_json()["error"]["fields"][
        "area"
    ]

    canonical_area = client.patch(
        "/api/me/profile",
        headers=headers,
        json={"area": {"barangay": "del pilar", "city": "cabadbaran city"}},
    )
    assert canonical_area.status_code == 200
    assert canonical_area.get_json()["profile"]["area"] == {
        "barangay": "Del Pilar",
        "city": "Cabadbaran City",
    }


def test_search_score_and_public_profile_privacy(
    client,
    phase3_profiles,
    monkeypatch,
):
    student = phase3_profiles["create"]("student")
    tutor = phase3_profiles["create"]("tutor")
    headers = _auth_headers(client, student["email"])
    impression_inserts = _mock_search_impression_store(monkeypatch)

    response = client.get(
        f"/api/search/tutors?subjectId={phase3_profiles['subject_id']}"
        "&level=senior_high",
        headers=headers,
    )

    assert response.status_code == 200
    payload = response.get_json()
    assert {
        "query",
        "total",
        "page",
        "limit",
        "results",
        "relaxedFilters",
        "suggestions",
    }.issubset(payload)
    assert payload["total"] == 1
    result = payload["results"][0]
    assert {
        "id",
        "userId",
        "role",
        "name",
        "photoUrl",
        "headline",
        "subjects",
        "area",
        "distanceMeters",
        "styleTags",
        "goalTags",
        "availability",
    }.issubset(result["profile"])
    assert result["profile"]["userId"] == tutor["id"]
    assert {
        "score",
        "scoreMode",
        "band",
        "reasons",
        "availabilityOverlap",
        "warnings",
        "breakdown",
    }.issubset(result["match"])
    assert result["match"]["score"] == 100
    assert result["match"]["scoreMode"] == "one-sided"
    assert result["match"]["knnRank"] == 1
    assert result["match"]["knnDistance"] >= 0
    assert result["impressionId"] == 1
    assert "_features" not in result
    assert payload["ranking"]["algorithm"] == (
        "scikit-learn NearestNeighbors"
    )
    assert payload["ranking"]["fittedTutorCount"] == 1
    assert payload["ranking"]["fitPerformed"] is True
    assert payload["ranking"]["featureCount"] > 5
    assert payload["searchId"]
    assert len(impression_inserts) == 1
    insert_sql, insert_params = impression_inserts[0]
    assert "INSERT INTO search_impressions" in insert_sql
    assert insert_params[1:7] == (
        student["id"],
        tutor["id"],
        "student",
        "tutor",
        1,
        100,
    )
    assert insert_params[-1] == "nearest_neighbors_v1"
    assert set(insert_params[7].obj) == {
        "subject",
        "availability",
        "budget",
        "distance",
        "styleGoal",
    }
    assert result["match"]["breakdown"] == {
        "subject": 0.35,
        "availability": 0.2,
        "budget": 0.15,
        "distance": 0.15,
        "styleGoal": 0.15,
    }
    assert "phone" not in result["profile"]
    assert "address" not in result["profile"]

    public_response = client.get(
        f"/api/profiles/{tutor['profile_id']}",
        headers=headers,
    )
    assert public_response.status_code == 200
    public = public_response.get_json()["profile"]
    assert "phone" not in public
    assert "address" not in public
    assert "email" not in public
    assert "birthdate" not in public


def test_search_feedback_requires_a_boolean_and_owns_the_impression(
    client,
    phase3_profiles,
    monkeypatch,
):
    student = phase3_profiles["create"]("student")
    headers = _auth_headers(client, student["email"])
    impression_id = 71
    calls = []

    def execute(sql, params=()):
        calls.append((sql, params))
        assert "WHERE id = %s AND viewer_id = %s" in sql
        if params[1:] == (impression_id, student["id"]):
            return impression_id
        return None

    monkeypatch.setattr(db, "execute", execute)
    path = f"/api/search/impressions/{impression_id}/feedback"

    invalid = client.post(
        path,
        json={"isGoodMatch": "yes"},
        headers=headers,
    )
    assert invalid.status_code == 400
    assert calls == []

    positive = client.post(
        path,
        json={"isGoodMatch": True},
        headers=headers,
    )
    assert positive.status_code == 200
    assert positive.get_json()["isGoodMatch"] is True
    assert calls[-1][1] == (True, impression_id, student["id"])

    negative = client.post(
        path,
        json={"isGoodMatch": False},
        headers=headers,
    )
    assert negative.status_code == 200
    assert negative.get_json()["isGoodMatch"] is False

    missing = client.post(
        "/api/search/impressions/72/feedback",
        json={"isGoodMatch": True},
        headers=headers,
    )
    assert missing.status_code == 404


def test_avatar_upload_replaces_previous_file_and_updates_profile(
    client,
    monkeypatch,
    phase3_profiles,
    tmp_path,
):
    user = phase3_profiles["create"]("student")
    headers = _auth_headers(client, user["email"])
    monkeypatch.setattr(flask_app, "BASE_DIR", tmp_path)

    invalid = client.post(
        "/api/me/photo",
        headers=headers,
        data={"photo": (io.BytesIO(b"not an image"), "avatar.png")},
        content_type="multipart/form-data",
    )
    assert invalid.status_code == 400

    at_limit_data = _PNG + b"x" * (10 * 1024 * 1024 - len(_PNG))
    at_limit = client.post(
        "/api/me/photo",
        headers=headers,
        data={"photo": (io.BytesIO(at_limit_data), "avatar.png")},
        content_type="multipart/form-data",
    )
    assert at_limit.status_code == 201
    at_limit_path = (
        tmp_path
        / "uploads"
        / "avatars"
        / at_limit.get_json()["photoUrl"].rsplit("/", 1)[1]
    )
    assert at_limit_path.stat().st_size == 10 * 1024 * 1024

    oversized = client.post(
        "/api/me/photo",
        headers=headers,
        data={
            "photo": (
                io.BytesIO(b"x" * (10 * 1024 * 1024 + 1)),
                "oversized.png",
            )
        },
        content_type="multipart/form-data",
    )
    assert oversized.status_code == 400
    assert oversized.get_json()["error"]["fields"]["photo"] == (
        "Keep the image at or under 10 MB."
    )

    first = client.post(
        "/api/me/photo",
        headers=headers,
        data={"photo": (io.BytesIO(_PNG), "avatar.png")},
        content_type="multipart/form-data",
    )
    assert first.status_code == 201
    first_url = first.get_json()["photoUrl"]
    avatar_dir = tmp_path / "uploads" / "avatars"
    first_path = avatar_dir / first_url.rsplit("/", 1)[1]
    assert first_path.read_bytes() == _PNG

    second = client.post(
        "/api/me/photo",
        headers=headers,
        data={"photo": (io.BytesIO(_PNG + b"\x00"), "avatar.png")},
        content_type="multipart/form-data",
    )
    assert second.status_code == 201
    second_url = second.get_json()["photoUrl"]
    assert second_url != first_url
    assert not first_path.exists()
    assert (avatar_dir / second_url.rsplit("/", 1)[1]).exists()

    profile = client.get("/api/me/profile", headers=headers).get_json()["profile"]
    assert profile["photoUrl"] == second_url
    assert profile["completeness"] == 95
    auth_user = client.get("/api/auth/me", headers=headers).get_json()["user"]
    assert auth_user["photoUrl"] == second_url


def test_avatar_upload_uses_configured_storage_directory(
    client,
    monkeypatch,
    phase3_profiles,
    tmp_path,
):
    user = phase3_profiles["create"]("student")
    headers = _auth_headers(client, user["email"])
    storage_dir = tmp_path / "persistent-uploads"
    monkeypatch.setenv("UPLOADS_DIR", str(storage_dir))

    response = client.post(
        "/api/me/photo",
        headers=headers,
        data={"photo": (io.BytesIO(_PNG), "avatar.png")},
        content_type="multipart/form-data",
    )

    assert response.status_code == 201
    photo_url = response.get_json()["photoUrl"]
    stored_photo = storage_dir / "avatars" / photo_url.rsplit("/", 1)[1]
    assert stored_photo.read_bytes() == _PNG
    assert client.get(photo_url).data == _PNG


def test_style_and_goal_reasons_use_deterministic_tag_order():
    score, style_common, goal_common = flask_app._style_goal_score(
        {"styleTags": ["visual", "discussion"], "goalTags": ["grades", "exam_prep"]},
        {
            "row": {
                "style_tags": ["visual", "discussion"],
                "goal_tags": ["grades", "exam_prep"],
            },
        },
        [],
        [],
    )

    assert score == 1
    assert style_common == ["discussion", "visual"]
    assert goal_common == ["exam_prep", "grades"]


def test_tutor_legitimacy_proofs_upload_search_view_and_delete(
    client,
    monkeypatch,
    phase3_profiles,
    tmp_path,
):
    student = phase3_profiles["create"]("student")
    tutor = phase3_profiles["create"]("tutor")
    student_headers = _auth_headers(client, student["email"])
    tutor_headers = _auth_headers(client, tutor["email"])
    storage_dir = tmp_path / "legitimacy-uploads"
    monkeypatch.setenv("UPLOADS_DIR", str(storage_dir))

    forbidden = client.post(
        "/api/me/legitimacy-proofs",
        headers=student_headers,
        data={"photo": (io.BytesIO(_PNG), "cert.png")},
        content_type="multipart/form-data",
    )
    assert forbidden.status_code == 403

    bad_type = client.post(
        "/api/me/legitimacy-proofs",
        headers=tutor_headers,
        data={"photo": (io.BytesIO(b"%PDF-1.4"), "cert.pdf", "application/pdf")},
        content_type="multipart/form-data",
    )
    assert bad_type.status_code == 400
    assert bad_type.get_json()["error"]["fields"]["photo"] == (
        "Use a JPG, PNG, or WebP image."
    )

    oversized = client.post(
        "/api/me/legitimacy-proofs",
        headers=tutor_headers,
        data={
            "photo": (
                io.BytesIO(_PNG + b"x" * (5 * 1024 * 1024)),
                "big.png",
            )
        },
        content_type="multipart/form-data",
    )
    assert oversized.status_code == 400
    assert oversized.get_json()["error"]["fields"]["photo"] == (
        "Keep the image at or under 5 MB."
    )

    at_limit_data = _PNG + b"x" * (5 * 1024 * 1024 - len(_PNG))
    uploaded = client.post(
        "/api/me/legitimacy-proofs",
        headers=tutor_headers,
        data={
            "photo": (io.BytesIO(at_limit_data), "award.png"),
            "caption": "Dean's Lister Certificate",
        },
        content_type="multipart/form-data",
    )
    assert uploaded.status_code == 201
    proof = uploaded.get_json()["proof"]
    assert proof["caption"] == "Dean's Lister Certificate"
    assert proof["fileSizeBytes"] == 5 * 1024 * 1024
    assert proof["imageUrl"].startswith("/uploads/legitimacy/")
    assert client.get(proof["imageUrl"]).data == at_limit_data

    search = client.get(
        "/api/search/tutors",
        query_string={"subject": phase3_profiles["subject_id"]},
        headers=student_headers,
    )
    assert search.status_code == 200
    tutor_item = next(
        item
        for item in search.get_json()["results"]
        if item["profile"]["id"] == tutor["profile_id"]
    )
    assert len(tutor_item["profile"]["legitimacyProofs"]) == 1
    assert tutor_item["profile"]["legitimacyProofs"][0]["id"] == proof["id"]

    public_view = client.get(
        f"/api/profiles/{tutor['profile_id']}",
        headers=student_headers,
    )
    assert public_view.status_code == 200
    assert len(public_view.get_json()["profile"]["legitimacyProofs"]) == 1

    removed = client.delete(
        f"/api/me/legitimacy-proofs/{proof['id']}",
        headers=tutor_headers,
    )
    assert removed.status_code == 200
    assert removed.get_json()["deletedId"] == proof["id"]
    stored_file = storage_dir / "legitimacy" / proof["imageUrl"].rsplit("/", 1)[1]
    assert not stored_file.exists()

    after_delete = client.get(
        f"/api/profiles/{tutor['profile_id']}",
        headers=student_headers,
    )
    assert after_delete.status_code == 200
    assert after_delete.get_json()["profile"]["legitimacyProofs"] == []
