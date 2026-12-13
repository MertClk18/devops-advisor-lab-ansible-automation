#!/bin/bash
# Runs once when the PostgreSQL volume is first created.
# The app uses a non-superuser role so the superuser always keeps
# reserved connection slots for monitoring.
set -e
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  CREATE ROLE app LOGIN PASSWORD '${APP_DB_PASSWORD}';
  GRANT ALL ON DATABASE ${POSTGRES_DB} TO app;
EOSQL
