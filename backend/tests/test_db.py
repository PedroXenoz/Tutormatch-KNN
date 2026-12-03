from unittest.mock import patch

import db
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb


class FakeCursor:
    def __init__(self, connection):
        self.connection = connection
        self.description = None

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, traceback):
        return False

    def execute(self, sql, params=()):
        self.connection.statements.append((sql, params))
        if "RETURNING ID" in sql.upper():
            self.description = ("id",)

    def fetchone(self):
        if self.description is not None:
            return {"id": self.connection.returned_id}
        return self.connection.row

    def fetchall(self):
        return self.connection.rows


class FakeConnection:
    def __init__(self, returned_id=None, row=None, rows=None):
        self.returned_id = returned_id
        self.row = row
        self.rows = rows or []
        self.statements = []
        self.committed = False
        self.rolled_back = False
        self.closed = False

    def cursor(self):
        return FakeCursor(self)

    def commit(self):
        self.committed = True

    def rollback(self):
        self.rolled_back = True

    def close(self):
        self.closed = True


def test_connection_uses_postgres_test_database_and_dict_rows(monkeypatch):
    monkeypatch.setenv("DB_HOST", "db.test.local")
    monkeypatch.setenv("DB_PORT", "5544")
    monkeypatch.setenv("DB_USER", "tutormatch_app")
    monkeypatch.setenv("DB_PASSWORD", "")
    monkeypatch.setenv("DB_SSLMODE", "disable")
    connection = FakeConnection()

    with patch("db.psycopg.connect", return_value=connection) as connect:
        assert db.get_connection() is connection

    settings = connect.call_args.kwargs
    assert settings["host"] == "db.test.local"
    assert settings["port"] == 5544
    assert settings["dbname"] == "tutormatch_test"
    assert settings["user"] == "tutormatch_app"
    assert settings["password"] == ""
    assert settings["sslmode"] == "disable"
    assert settings["row_factory"] is dict_row
    assert connection.statements == [("SET TIME ZONE 'UTC'", ())]


def test_connection_uses_database_url_when_configured(monkeypatch):
    database_url = (
        "postgresql://test_user:test_password@db.example.test/tutormatch"
        "?sslmode=require"
    )
    monkeypatch.setenv("DATABASE_URL", database_url)
    connection = FakeConnection()

    with patch("db.psycopg.connect", return_value=connection) as connect:
        assert db.get_connection() is connection

    assert connect.call_args.args == (database_url,)
    assert connect.call_args.kwargs == {"row_factory": dict_row}
    assert connection.statements == [("SET TIME ZONE 'UTC'", ())]


def test_explicit_database_uses_discrete_settings_even_with_database_url(
    monkeypatch,
):
    monkeypatch.setenv(
        "DATABASE_URL",
        "postgresql://test_user:test_password@db.example.test/production",
    )
    monkeypatch.setenv("DB_NAME", "tutormatch")
    connection = FakeConnection()

    with patch("db.psycopg.connect", return_value=connection) as connect:
        assert db.get_connection(database="tutormatch_test") is connection

    assert connect.call_args.args == ()
    assert connect.call_args.kwargs["dbname"] == "tutormatch_test"


def test_live_postgres_connection_uses_test_database():
    row = db.query_one("SELECT current_database() AS database_name")

    assert row["database_name"] == "tutormatch_test"
    tables = db.query_all(
        """
        SELECT table_name
        FROM information_schema.tables
        WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
        """
    )
    table_names = {table["table_name"] for table in tables}
    assert {"users", "profiles", "subjects", "refresh_tokens"} <= table_names

    subject_count = db.query_one("SELECT COUNT(*) AS count FROM subjects")
    assert subject_count["count"] > 0

    timestamp = db.query_one("SELECT CURRENT_TIMESTAMP AS timestamp")
    assert timestamp["timestamp"].tzinfo is not None
    assert timestamp["timestamp"].utcoffset().total_seconds() == 0


def test_postgres_jsonb_and_returning_work_without_persisting_test_data():
    connection = db.get_connection()
    try:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO analytics_events (name, payload)
                VALUES (%s, %s)
                RETURNING id
                """,
                ("phase1_db_adapter_test", Jsonb({"source": "pytest"})),
            )
            event_id = cursor.fetchone()["id"]
            cursor.execute(
                "SELECT payload FROM analytics_events WHERE id = %s",
                (event_id,),
            )
            assert cursor.fetchone()["payload"] == {"source": "pytest"}
    finally:
        connection.rollback()
        connection.close()


def test_execute_returns_only_an_explicit_returning_id(monkeypatch):
    connection = FakeConnection(returned_id=42)
    monkeypatch.setattr(db, "get_connection", lambda: connection)

    result = db.execute("INSERT INTO users (name) VALUES (%s) RETURNING id", ("A",))

    assert result == 42
    assert connection.committed
    assert connection.closed


def test_execute_without_returning_id_returns_none(monkeypatch):
    connection = FakeConnection()
    monkeypatch.setattr(db, "get_connection", lambda: connection)

    result = db.execute("UPDATE users SET name = %s WHERE id = %s", ("A", 1))

    assert result is None
    assert connection.committed
    assert connection.closed


def test_execute_rolls_back_and_reraises_write_errors(monkeypatch):
    class FailingCursor(FakeCursor):
        def execute(self, sql, params=()):
            raise RuntimeError("write failed")

    class FailingConnection(FakeConnection):
        def cursor(self):
            return FailingCursor(self)

    connection = FailingConnection()
    monkeypatch.setattr(db, "get_connection", lambda: connection)

    try:
        db.execute("INSERT INTO users (name) VALUES (%s)", ("A",))
    except RuntimeError as error:
        assert str(error) == "write failed"
    else:
        raise AssertionError("Expected write failure to propagate.")

    assert connection.rolled_back
    assert connection.closed
