"""PostgreSQL connection and query helpers."""

import os
from contextlib import contextmanager
from pathlib import Path

import psycopg
from dotenv import load_dotenv
from psycopg.rows import dict_row

load_dotenv(Path(__file__).resolve().parent / ".env")


def get_connection(database=None):
    """Open a PostgreSQL connection that returns rows keyed by column name."""
    database_url = (os.getenv("DATABASE_URL") or "").strip()
    if database is None and database_url:
        connection = psycopg.connect(database_url, row_factory=dict_row)
    else:
        connection = psycopg.connect(
            host=os.getenv("DB_HOST", "127.0.0.1"),
            port=int(os.getenv("DB_PORT", "5432")),
            dbname=database or os.getenv("DB_NAME", "tutormatch"),
            user=os.getenv("DB_USER", "tutormatch_app"),
            password=os.getenv("DB_PASSWORD", ""),
            sslmode=os.getenv("DB_SSLMODE", "disable"),
            row_factory=dict_row,
        )
    with connection.cursor() as cursor:
        cursor.execute("SET TIME ZONE 'UTC'")
    return connection


def query_one(sql, params=()):
    """Run a SELECT and return the first row, or None."""
    connection = get_connection()
    try:
        with connection.cursor() as cursor:
            cursor.execute(sql, params)
            return cursor.fetchone()
    finally:
        connection.close()


def query_all(sql, params=()):
    """Run a SELECT and return all rows as dictionaries."""
    connection = get_connection()
    try:
        with connection.cursor() as cursor:
            cursor.execute(sql, params)
            return cursor.fetchall()
    finally:
        connection.close()


def execute(sql, params=()):
    """Run a write statement and return its explicit RETURNING id, if any."""
    connection = get_connection()
    try:
        with connection.cursor() as cursor:
            cursor.execute(sql, params)
            row = cursor.fetchone() if cursor.description is not None else None
            connection.commit()
            return row["id"] if row is not None and "id" in row else None
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()


@contextmanager
def transaction():
    """Group several statements into one PostgreSQL transaction."""
    connection = get_connection()
    try:
        yield connection
        connection.commit()
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()


def test_connection():
    """Return whether PostgreSQL accepts a simple query."""
    try:
        row = query_one("SELECT 1 AS ok")
    except psycopg.Error:
        return False
    return bool(row and row["ok"] == 1)
