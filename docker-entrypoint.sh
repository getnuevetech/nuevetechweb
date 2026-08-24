#!/bin/sh
set -eu

# Allow one-off commands that don't need DB (e.g. debugging) via SKIP_DB_WAIT=1
wait_for_db() {
  if [ "${SKIP_DB_WAIT:-0}" = "1" ]; then
    return 0
  fi

  if [ -z "${DATABASE_URL:-}" ]; then
    echo "DATABASE_URL is not set" >&2
    exit 1
  fi

  echo "Waiting for database..."
  i=0
  max="${DB_WAIT_MAX_ATTEMPTS:-60}"
  while [ "$i" -lt "$max" ]; do
    if node --input-type=module -e "
      import mysql from 'mysql2/promise';
      const url = process.env.DATABASE_URL;
      const conn = await mysql.createConnection(url);
      await conn.ping();
      await conn.end();
    " 2>/dev/null; then
      echo "Database is ready."
      return 0
    fi
    i=$((i + 1))
    sleep 2
  done

  echo "Database did not become ready in time." >&2
  exit 1
}

push_schema() {
  if [ "${SKIP_DB_WAIT:-0}" = "1" ] || [ "${RUN_DB_PUSH:-1}" != "1" ]; then
    return 0
  fi
  echo "Syncing database schema (drizzle-kit push)..."
  npx --no-install drizzle-kit push --force
}

wait_for_db
push_schema

exec "$@"
