\set ON_ERROR_STOP on

\if :{?app_password}
\else
  \echo 'Missing -v app_password=<password>'
  \quit 1
\endif

SELECT format(
  'CREATE ROLE tutormatch_app LOGIN PASSWORD %L',
  :'app_password'
)
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tutormatch_app')
\gexec

ALTER ROLE tutormatch_app
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT
  PASSWORD :'app_password';

SELECT 'CREATE DATABASE tutormatch'
WHERE NOT EXISTS (
  SELECT 1 FROM pg_database WHERE datname = 'tutormatch'
)
\gexec

SELECT 'CREATE DATABASE tutormatch_test'
WHERE NOT EXISTS (
  SELECT 1 FROM pg_database WHERE datname = 'tutormatch_test'
)
\gexec

\connect tutormatch
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER SCHEMA public OWNER TO postgres;
GRANT CONNECT ON DATABASE tutormatch TO tutormatch_app;
GRANT USAGE ON SCHEMA public TO tutormatch_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO tutormatch_app;
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO tutormatch_app;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO tutormatch_app;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO tutormatch_app;

\connect tutormatch_test
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER SCHEMA public OWNER TO postgres;
GRANT CONNECT ON DATABASE tutormatch_test TO tutormatch_app;
GRANT USAGE ON SCHEMA public TO tutormatch_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO tutormatch_app;
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO tutormatch_app;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO tutormatch_app;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO tutormatch_app;
