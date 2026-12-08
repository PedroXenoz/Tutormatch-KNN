"""Admin dashboard API routes and private tutor-evidence handling."""

import re
import uuid
from pathlib import Path

from flask import (
    Blueprint,
    current_app,
    g,
    jsonify,
    request,
    send_file,
)

import db
from security import admin_required, login_required, now_utc

admin_bp = Blueprint("admin", __name__, url_prefix="/api/admin")
verification_bp = Blueprint("verification", __name__, url_prefix="/api")

_EVIDENCE_TYPES = {
    ".pdf": ("application/pdf", lambda data: data.startswith(b"%PDF-")),
    ".jpg": ("image/jpeg", lambda data: data.startswith(b"\xff\xd8\xff")),
    ".jpeg": ("image/jpeg", lambda data: data.startswith(b"\xff\xd8\xff")),
    ".png": (
        "image/png",
        lambda data: data.startswith(b"\x89PNG\r\n\x1a\n"),
    ),
}
_EVIDENCE_KEY = re.compile(r"^[0-9a-f]{32}\.(?:pdf|jpg|jpeg|png)$")
_MAX_EVIDENCE_BYTES = 5 * 1024 * 1024
_MAX_REQUEST_OVERHEAD = 128 * 1024
_MAX_REASON_LENGTH = 1000


def _error(code, message, status):
    return jsonify({"error": {"code": code, "message": message}}), status


def _json_object():
    data = request.get_json(silent=True)
    return data if isinstance(data, dict) else None


def _admin_id():
    return g.auth_context["user_id"]


def _audit(cursor, action, target_type, target_id, reason):
    cursor.execute(
        """
        INSERT INTO admin_audit_log
            (admin_id, action, target_type, target_id, reason)
        VALUES (%s, %s, %s, %s, %s)
        """,
        (_admin_id(), action, target_type, str(target_id), reason),
    )


def _verification_storage_dir():
    return Path(current_app.config["VERIFICATION_STORAGE_DIR"])


def _verification_payload(row):
    return {
        "id": row["id"],
        "status": row["status"],
        "evidence_note": row["evidence_note"],
        "has_evidence": bool(row["evidence_key"]),
        "evidence_extension": (
            row["evidence_key"].rsplit(".", 1)[-1]
            if row["evidence_key"]
            else ""
        ),
        "submitted_at": row["submitted_at"],
        "reviewed_at": row["reviewed_at"],
        "decision_reason": row["decision_reason"],
    }


@admin_bp.get("/overview")
@admin_required
def overview():
    with db.transaction() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT COUNT(*) AS total
                FROM verification_requests
                WHERE status = 'pending'
                """
            )
            pending = cursor.fetchone()["total"]
            cursor.execute(
                "SELECT COUNT(*) AS total FROM reports WHERE status = 'open'"
            )
            open_reports = cursor.fetchone()["total"]
            cursor.execute(
                "SELECT role, COUNT(*) AS total FROM users GROUP BY role"
            )
            by_role = {
                row["role"]: row["total"] for row in cursor.fetchall()
            }
            cursor.execute(
                "SELECT status, COUNT(*) AS total FROM users GROUP BY status"
            )
            by_status = {
                row["status"]: row["total"] for row in cursor.fetchall()
            }
    return jsonify(
        pending_verifications=pending,
        open_reports=open_reports,
        users_by_role=by_role,
        users_by_status=by_status,
    )


@admin_bp.get("/verifications")
@admin_required
def list_verifications():
    status = request.args.get("status", "pending")
    if status not in {"pending", "approved", "rejected"}:
        return _error("VALIDATION_ERROR", "Invalid verification status.", 400)

    rows = db.query_all(
        """
        SELECT v.id, v.status, v.evidence_note, v.evidence_key,
               v.submitted_at, v.reviewed_at, v.decision_reason,
               u.id AS tutor_id, u.name AS tutor_name, u.email AS tutor_email
        FROM verification_requests v
        JOIN users u ON u.id = v.tutor_id
        WHERE v.status = %s
        ORDER BY v.submitted_at ASC, v.id ASC
        LIMIT 200
        """,
        (status,),
    )
    return jsonify(
        items=[
            {
                **_verification_payload(row),
                "tutor_id": row["tutor_id"],
                "tutor_name": row["tutor_name"],
                "tutor_email": row["tutor_email"],
            }
            for row in rows
        ]
    )


@admin_bp.get("/verifications/<int:verification_id>/evidence")
@admin_required
def download_verification_evidence(verification_id):
    row = db.query_one(
        "SELECT evidence_key FROM verification_requests WHERE id = %s",
        (verification_id,),
    )
    if not row or not row["evidence_key"]:
        return _error("NOT_FOUND", "Evidence not found.", 404)

    evidence_key = row["evidence_key"]
    if not _EVIDENCE_KEY.fullmatch(evidence_key):
        current_app.logger.error(
            "Invalid evidence storage key for verification %s",
            verification_id,
        )
        return _error("NOT_FOUND", "Evidence not found.", 404)

    storage_dir = _verification_storage_dir().resolve()
    evidence_path = (storage_dir / evidence_key).resolve()
    if evidence_path.parent != storage_dir or not evidence_path.is_file():
        return _error("NOT_FOUND", "Evidence file is unavailable.", 404)

    response = send_file(
        evidence_path,
        mimetype="application/octet-stream",
        as_attachment=True,
        download_name=f"tutor-evidence{evidence_path.suffix.lower()}",
        conditional=False,
        max_age=0,
    )
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    return response


@admin_bp.post("/verifications/<int:verification_id>/decision")
@admin_required
def decide_verification(verification_id):
    data = _json_object()
    if data is None or not isinstance(data.get("approve"), bool):
        return _error("VALIDATION_ERROR", "Choose approve or reject.", 400)
    reason = data.get("reason")
    if not isinstance(reason, str) or not reason.strip():
        return _error("VALIDATION_ERROR", "A decision reason is required.", 400)
    reason = reason.strip()
    if len(reason) > _MAX_REASON_LENGTH:
        return _error("VALIDATION_ERROR", "The reason is too long.", 400)

    approve = data["approve"]
    with db.transaction() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT tutor_id, status
                FROM verification_requests
                WHERE id = %s
                FOR UPDATE
                """,
                (verification_id,),
            )
            verification = cursor.fetchone()
            if not verification:
                return _error("NOT_FOUND", "Verification request not found.", 404)
            if verification["status"] != "pending":
                return _error(
                    "CONFLICT",
                    "This verification request was already reviewed.",
                    409,
                )

            tutor_id = verification["tutor_id"]
            cursor.execute(
                "SELECT role FROM users WHERE id = %s FOR UPDATE",
                (tutor_id,),
            )
            tutor = cursor.fetchone()
            if not tutor or tutor["role"] != "tutor":
                return _error("CONFLICT", "The account is no longer a tutor.", 409)

            status = "approved" if approve else "rejected"
            reviewed_at = now_utc()
            cursor.execute(
                """
                UPDATE verification_requests
                SET status = %s, reviewed_by = %s, reviewed_at = %s,
                    decision_reason = %s
                WHERE id = %s
                """,
                (status, _admin_id(), reviewed_at, reason, verification_id),
            )
            if approve:
                cursor.execute(
                    """
                    UPDATE profiles
                    SET verified_at = %s, updated_at = %s
                    WHERE user_id = %s
                    """,
                    (reviewed_at, reviewed_at, tutor_id),
                )
            _audit(
                cursor,
                f"verification.{status}",
                "verification",
                verification_id,
                reason,
            )
    return jsonify({"ok": True, "status": status})


@admin_bp.get("/reports")
@admin_required
def list_reports():
    status = request.args.get("status", "open")
    if status not in {"open", "resolved", "dismissed"}:
        return _error("VALIDATION_ERROR", "Invalid report status.", 400)

    rows = db.query_all(
        """
        SELECT r.id, r.reporter_id, r.reported_user_id, r.conversation_id,
               r.reason, r.details, r.status, r.created_at,
               reporter.name AS reporter_name,
               reported.name AS reported_name,
               COALESCE((
                   SELECT json_agg(json_build_object(
                       'id', e.id,
                       'content_type', e.content_type,
                       'file_size_bytes', e.file_size_bytes
                   ) ORDER BY e.id)
                   FROM report_evidence e
                   WHERE e.report_id = r.id
               ), '[]'::json) AS evidence
        FROM reports r
        JOIN users reporter ON reporter.id = r.reporter_id
        JOIN users reported ON reported.id = r.reported_user_id
        WHERE r.status = %s
        ORDER BY r.created_at DESC, r.id DESC
        LIMIT 200
        """,
        (status,),
    )
    return jsonify(
        items=[
            {
                "id": row["id"],
                "reporter_id": row["reporter_id"],
                "reported_user_id": row["reported_user_id"],
                "conversation_id": row["conversation_id"],
                "reason": row["reason"],
                "details": row["details"] or "",
                "status": row["status"],
                "created_at": row["created_at"],
                "reporter_name": row["reporter_name"],
                "reported_name": row["reported_name"],
                "evidence": row["evidence"] or [],
            }
            for row in rows
        ]
    )


@admin_bp.get("/reports/<int:report_id>/evidence/<int:evidence_id>")
@admin_required
def download_report_evidence(report_id, evidence_id):
    row = db.query_one(
        """
        SELECT e.evidence_key, e.content_type
        FROM report_evidence e
        WHERE e.id = %s AND e.report_id = %s
        """,
        (evidence_id, report_id),
    )
    if not row:
        return _error("NOT_FOUND", "Report evidence not found.", 404)

    evidence_key = row["evidence_key"]
    if not re.fullmatch(r"[0-9a-f]{32}\.(?:jpg|png|webp)", evidence_key):
        return _error("NOT_FOUND", "Report evidence not found.", 404)
    evidence_path = (
        Path(current_app.config["REPORT_STORAGE_DIR"]) / evidence_key
    )
    if not evidence_path.is_file():
        return _error("NOT_FOUND", "The report evidence file is unavailable.", 404)
    return send_file(
        evidence_path,
        mimetype=row["content_type"],
        as_attachment=False,
        conditional=False,
        max_age=0,
    )


@admin_bp.post("/reports/<int:report_id>/resolve")
@admin_required
def resolve_report(report_id):
    data = _json_object()
    if data is None:
        return _error("VALIDATION_ERROR", "A JSON request body is required.", 400)
    status = data.get("status")
    note = data.get("note")
    suspend_target = data.get("suspend_target", False)
    if status not in {"resolved", "dismissed"}:
        return _error(
            "VALIDATION_ERROR",
            "Choose resolved or dismissed.",
            400,
        )
    if not isinstance(note, str) or not note.strip():
        return _error("VALIDATION_ERROR", "A resolution note is required.", 400)
    note = note.strip()
    if len(note) > _MAX_REASON_LENGTH:
        return _error("VALIDATION_ERROR", "The note is too long.", 400)
    if not isinstance(suspend_target, bool):
        return _error("VALIDATION_ERROR", "suspend_target must be a boolean.", 400)
    if suspend_target and status != "resolved":
        return _error(
            "VALIDATION_ERROR",
            "Only a resolved report can suspend its target.",
            400,
        )

    now = now_utc()
    with db.transaction() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT reported_user_id, status
                FROM reports
                WHERE id = %s
                FOR UPDATE
                """,
                (report_id,),
            )
            report = cursor.fetchone()
            if not report:
                return _error("NOT_FOUND", "Report not found.", 404)
            if report["status"] != "open":
                return _error("CONFLICT", "This report is already closed.", 409)

            target_id = report["reported_user_id"]
            target = None
            if suspend_target:
                cursor.execute(
                    """
                    SELECT role, status
                    FROM users
                    WHERE id = %s
                    FOR UPDATE
                    """,
                    (target_id,),
                )
                target = cursor.fetchone()
                if not target:
                    return _error("NOT_FOUND", "Reported account not found.", 404)
                if target["role"] == "admin":
                    return _error(
                        "FORBIDDEN",
                        "Admin accounts cannot be suspended from a report.",
                        403,
                    )

            cursor.execute(
                """
                UPDATE reports
                SET status = %s, reviewed_at = %s, resolved_by = %s,
                    resolved_at = %s, resolution_note = %s
                WHERE id = %s
                """,
                (status, now, _admin_id(), now, note, report_id),
            )
            _audit(cursor, f"report.{status}", "report", report_id, note)
            if suspend_target and target and target["status"] != "suspended":
                cursor.execute(
                    """
                    UPDATE users
                    SET status = 'suspended',
                        session_version = session_version + 1,
                        updated_at = %s
                    WHERE id = %s
                    """,
                    (now, target_id),
                )
                _audit(
                    cursor,
                    "user.suspend",
                    "user",
                    target_id,
                    f"Report {report_id}: {note}",
                )
    return jsonify({"ok": True, "status": status})


@admin_bp.get("/users")
@admin_required
def list_users():
    query = request.args.get("q", "").strip()
    role = request.args.get("role")
    status = request.args.get("status")
    if len(query) > 120:
        return _error("VALIDATION_ERROR", "Search text is too long.", 400)
    if role and role not in {"student", "tutor", "admin"}:
        return _error("VALIDATION_ERROR", "Invalid account role.", 400)
    if status and status not in {"active", "suspended"}:
        return _error("VALIDATION_ERROR", "Invalid account status.", 400)

    clauses = []
    params = []
    if query:
        escaped_query = query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        clauses.append("(u.email ILIKE %s ESCAPE '\\' OR u.name ILIKE %s ESCAPE '\\')")
        params.extend((f"%{escaped_query}%", f"%{escaped_query}%"))
    if role:
        clauses.append("u.role = %s")
        params.append(role)
    if status:
        clauses.append("u.status = %s")
        params.append(status)
    where = f"WHERE {' AND '.join(clauses)}" if clauses else ""

    rows = db.query_all(
        f"""
        SELECT u.id, u.email, u.role, u.status, u.created_at, u.name,
               (p.verified_at IS NOT NULL) AS verified
        FROM users u
        LEFT JOIN profiles p ON p.user_id = u.id
        {where}
        ORDER BY u.created_at DESC, u.id DESC
        LIMIT 200
        """,
        tuple(params),
    )
    return jsonify({"items": rows})


@admin_bp.post("/users/<int:user_id>/status")
@admin_required
def set_user_status(user_id):
    data = _json_object()
    if data is None:
        return _error("VALIDATION_ERROR", "A JSON request body is required.", 400)
    status = data.get("status")
    reason = data.get("reason")
    if status not in {"active", "suspended"}:
        return _error("VALIDATION_ERROR", "Invalid account status.", 400)
    if not isinstance(reason, str) or not reason.strip():
        return _error("VALIDATION_ERROR", "A reason is required.", 400)
    reason = reason.strip()
    if len(reason) > _MAX_REASON_LENGTH:
        return _error("VALIDATION_ERROR", "The reason is too long.", 400)
    if user_id == _admin_id():
        return _error(
            "FORBIDDEN",
            "You cannot change your own account status.",
            403,
        )

    with db.transaction() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT role, status
                FROM users
                WHERE id = %s
                FOR UPDATE
                """,
                (user_id,),
            )
            user = cursor.fetchone()
            if not user:
                return _error("NOT_FOUND", "Account not found.", 404)
            if user["role"] == "admin":
                return _error(
                    "FORBIDDEN",
                    "Admin accounts cannot be changed here.",
                    403,
                )
            if user["status"] == status:
                return _error("CONFLICT", "Account already has this status.", 409)

            now = now_utc()
            cursor.execute(
                """
                UPDATE users
                SET status = %s, session_version = session_version + 1,
                    updated_at = %s
                WHERE id = %s
                """,
                (status, now, user_id),
            )
            _audit(
                cursor,
                "user.suspend" if status == "suspended" else "user.restore",
                "user",
                user_id,
                reason,
            )
    return jsonify({"ok": True, "status": status})


@admin_bp.delete("/users/<int:user_id>")
@admin_required
def delete_user(user_id):
    data = _json_object()
    if data is None:
        return _error("VALIDATION_ERROR", "A JSON request body is required.", 400)
    reason = data.get("reason")
    if not isinstance(reason, str) or not reason.strip():
        return _error("VALIDATION_ERROR", "A reason is required.", 400)
    reason = reason.strip()
    if len(reason) > _MAX_REASON_LENGTH:
        return _error("VALIDATION_ERROR", "The reason is too long.", 400)
    if user_id == _admin_id():
        return _error("FORBIDDEN", "You cannot delete your own account.", 403)

    evidence_keys = []
    with db.transaction() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT role
                FROM users
                WHERE id = %s
                FOR UPDATE
                """,
                (user_id,),
            )
            user = cursor.fetchone()
            if not user:
                return _error("NOT_FOUND", "Account not found.", 404)
            if user["role"] == "admin":
                return _error(
                    "FORBIDDEN",
                    "Admin accounts cannot be deleted here.",
                    403,
                )

            cursor.execute(
                """
                SELECT EXISTS (
                    SELECT 1 FROM verification_requests WHERE tutor_id = %s
                ) AS has_verification_history
                """,
                (user_id,),
            )
            if cursor.fetchone()["has_verification_history"]:
                return _error(
                    "CONFLICT",
                    "Accounts with tutor verification history cannot be deleted here.",
                    409,
                )

            cursor.execute(
                """
                SELECT e.evidence_key
                FROM report_evidence e
                JOIN reports r ON r.id = e.report_id
                WHERE r.reporter_id = %s OR r.reported_user_id = %s
                """,
                (user_id, user_id),
            )
            evidence_keys = [row["evidence_key"] for row in cursor.fetchall()]

            cursor.execute(
                """
                SELECT t.image_key
                FROM tutor_legitimacy_proofs t
                JOIN profiles p ON p.id = t.profile_id
                WHERE p.user_id = %s
                """,
                (user_id,),
            )
            legitimacy_keys = [row["image_key"] for row in cursor.fetchall()]

            _audit(cursor, "user.delete", "user", user_id, reason)
            cursor.execute("DELETE FROM users WHERE id = %s", (user_id,))

    uploads_dir = Path(
        current_app.config.get("UPLOADS_DIR")
        or (Path(current_app.root_path) / "uploads")
    )
    for image_key in legitimacy_keys:
        if re.fullmatch(r"\d+-[a-f0-9]{16}\.(?:jpg|png|webp)", image_key):
            try:
                (uploads_dir / "legitimacy" / image_key).unlink(missing_ok=True)
            except OSError:
                current_app.logger.exception(
                    "Failed to remove legitimacy proof for deleted user %s",
                    user_id,
                )

    storage_dir = Path(current_app.config["REPORT_STORAGE_DIR"])
    for evidence_key in evidence_keys:
        if not re.fullmatch(r"[0-9a-f]{32}\.(?:jpg|png|webp)", evidence_key):
            current_app.logger.error(
                "Skipped deleting report evidence with invalid key for deleted user %s",
                user_id,
            )
            return _error(
                "CLEANUP_FAILED",
                "The account was deleted, but related evidence cleanup failed.",
                500,
            )
        evidence_path = storage_dir / evidence_key
        try:
            if evidence_path.is_file():
                evidence_path.unlink()
        except OSError:
            current_app.logger.exception(
                "Failed to remove report evidence for deleted user %s",
                user_id,
            )
            return _error(
                "CLEANUP_FAILED",
                "The account was deleted, but related evidence cleanup failed.",
                500,
            )

    return jsonify({"ok": True})


@admin_bp.get("/audit")
@admin_required
def audit_log():
    rows = db.query_all(
        """
        SELECT a.id, a.action, a.target_type, a.target_id, a.reason,
               a.created_at, u.name AS admin_name
        FROM admin_audit_log a
        JOIN users u ON u.id = a.admin_id
        ORDER BY a.created_at DESC, a.id DESC
        LIMIT 200
        """
    )
    return jsonify({"items": rows})


@verification_bp.get("/me/verification")
@login_required
def my_verification():
    user_id = g.auth_context["user_id"]
    if g.auth_context["role"] != "tutor":
        return _error("FORBIDDEN", "Only tutors can submit evidence.", 403)

    row = db.query_one(
        """
        SELECT p.verified_at, v.id, v.status, v.evidence_note,
               v.submitted_at, v.reviewed_at, v.decision_reason,
               v.evidence_key
        FROM profiles p
        LEFT JOIN LATERAL (
            SELECT *
            FROM verification_requests
            WHERE tutor_id = p.user_id
            ORDER BY submitted_at DESC, id DESC
            LIMIT 1
        ) v ON TRUE
        WHERE p.user_id = %s
        """,
        (user_id,),
    )
    if not row:
        return _error("NOT_FOUND", "Tutor profile not found.", 404)
    return jsonify(
        {
            "verified": row["verified_at"] is not None,
            "request": None
            if row["id"] is None
            else {
                "id": row["id"],
                "status": row["status"],
                "evidence_note": row["evidence_note"],
                "has_evidence": bool(row["evidence_key"]),
                "evidence_extension": (
                    row["evidence_key"].rsplit(".", 1)[-1]
                    if row["evidence_key"]
                    else ""
                ),
                "submitted_at": row["submitted_at"],
                "reviewed_at": row["reviewed_at"],
                "decision_reason": row["decision_reason"],
            },
        }
    )


@verification_bp.post("/me/verification")
@login_required
def submit_verification():
    user_id = g.auth_context["user_id"]
    if g.auth_context["role"] != "tutor":
        return _error("FORBIDDEN", "Only tutors can submit evidence.", 403)

    request.max_content_length = _MAX_EVIDENCE_BYTES + _MAX_REQUEST_OVERHEAD
    upload = request.files.get("evidence")
    note = request.form.get("note", "").strip()
    if upload is None or not upload.filename:
        return _error("VALIDATION_ERROR", "Choose an evidence file.", 400)
    if not note:
        return _error("VALIDATION_ERROR", "Describe your evidence.", 400)
    if len(note) > 1000:
        return _error("VALIDATION_ERROR", "The evidence note is too long.", 400)

    extension = Path(upload.filename).suffix.lower()
    evidence_type = _EVIDENCE_TYPES.get(extension)
    if evidence_type is None:
        return _error(
            "VALIDATION_ERROR",
            "Use a PDF, JPG, JPEG, or PNG evidence file.",
            400,
        )
    data = upload.read(_MAX_EVIDENCE_BYTES + 1)
    if not data or len(data) > _MAX_EVIDENCE_BYTES:
        return _error(
            "VALIDATION_ERROR",
            "Evidence files must be 5 MB or smaller.",
            400,
        )
    if not evidence_type[1](data):
        return _error(
            "VALIDATION_ERROR",
            "The file contents do not match its file type.",
            400,
        )

    storage_dir = _verification_storage_dir()
    storage_dir.mkdir(parents=True, exist_ok=True)
    evidence_key = f"{uuid.uuid4().hex}{extension}"
    evidence_path = storage_dir / evidence_key
    try:
        with db.transaction() as connection:
            with connection.cursor() as cursor:
                cursor.execute(
                    """
                    SELECT u.role, p.verified_at
                    FROM users u
                    JOIN profiles p ON p.user_id = u.id
                    WHERE u.id = %s
                    FOR UPDATE OF u, p
                    """,
                    (user_id,),
                )
                user = cursor.fetchone()
                if not user or user["role"] != "tutor":
                    return _error("NOT_FOUND", "Tutor profile not found.", 404)
                if user["verified_at"] is not None:
                    return _error("CONFLICT", "This tutor is already verified.", 409)
                cursor.execute(
                    """
                    SELECT 1
                    FROM verification_requests
                    WHERE tutor_id = %s AND status = 'pending'
                    """,
                    (user_id,),
                )
                if cursor.fetchone():
                    return _error(
                        "CONFLICT",
                        "A verification request is already pending.",
                        409,
                    )
                evidence_path.write_bytes(data)
                cursor.execute(
                    """
                    INSERT INTO verification_requests
                        (tutor_id, evidence_note, evidence_key)
                    VALUES (%s, %s, %s)
                    RETURNING id, status, submitted_at
                    """,
                    (user_id, note, evidence_key),
                )
                row = cursor.fetchone()
    except Exception:
        evidence_path.unlink(missing_ok=True)
        raise

    return (
        jsonify(
            {
                "request": {
                    "id": row["id"],
                    "status": row["status"],
                    "evidence_note": note,
                    "has_evidence": True,
                    "submitted_at": row["submitted_at"],
                    "reviewed_at": None,
                    "decision_reason": None,
                }
            }
        ),
        201,
    )
