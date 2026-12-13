"""Small web app used as the workload for the AWS DevOps Agent case study.

It is intentionally fragile:
- /search opens a new database connection per request and holds it while
  a slow query runs, so heavy traffic exhausts PostgreSQL connections.
- If the flag file /flags/leak exists at startup, a background thread
  allocates memory until the container is OOM-killed and restarted.
"""
import logging
import os
import threading
import time

import psycopg2
from flask import Flask, request

DSN = os.environ["DATABASE_URL"]
VERSION = os.environ.get("APP_VERSION", "1.0.0")
SEARCH_DELAY = float(os.environ.get("SEARCH_DELAY", "2"))
LEAK_FLAG = "/flags/leak"
LEAK_MB_PER_SECOND = int(os.environ.get("LEAK_MB_PER_SECOND", "8"))

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
log = logging.getLogger("lab-app")

app = Flask(__name__)
_cache = []  # grows when the leak is active


def _connect():
    return psycopg2.connect(DSN, connect_timeout=3)


@app.get("/")
def index():
    return {"service": "lab-app", "version": VERSION}


@app.get("/health")
def health():
    try:
        conn = _connect()
        conn.close()
        return {"status": "ok", "version": VERSION}
    except psycopg2.OperationalError as exc:
        log.error("health check: database connection failed: %s", str(exc).strip())
        return {"status": "db_error"}, 503


@app.get("/search")
def search():
    q = request.args.get("q", "")
    try:
        conn = _connect()
    except psycopg2.OperationalError as exc:
        log.error("search: database connection failed: %s", str(exc).strip())
        return {"error": "database unavailable"}, 503
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_sleep(%s), %s", (SEARCH_DELAY, q))
            cur.fetchone()
        return {"q": q, "results": []}
    finally:
        conn.close()


def _leak_loop():
    log.warning("result cache warm-up enabled")
    while True:
        _cache.append(b"x" * (LEAK_MB_PER_SECOND * 1024 * 1024))
        if len(_cache) % 4 == 0:
            log.info("result cache size: %d MB", len(_cache) * LEAK_MB_PER_SECOND)
        time.sleep(1)


log.info("lab-app starting, version %s", VERSION)
if os.path.exists(LEAK_FLAG):
    threading.Thread(target=_leak_loop, daemon=True).start()
