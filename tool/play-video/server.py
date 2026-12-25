#!/usr/bin/env python3
"""A throwaway Nazaha server for filming the app on an emulator.

Answers the app's calls from a scratch database built from the migration files, and lets the filming
script act as the proctor: GET /_proctor/open | scan | start | end. Test people only."""
import http.server
import json
import os
import subprocess
import sys
import threading
import types

import psycopg

sys.modules.setdefault("playwright", types.ModuleType("playwright"))
sync_api = types.ModuleType("playwright.sync_api")
sync_api.sync_playwright = None
sys.modules.setdefault("playwright.sync_api", sync_api)
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "tool", "panel-e2e"))
from harness import Backend  # noqa: E402

DB = "nazaha_video"


def build():
    subprocess.run(["dropdb", "--if-exists", DB], check=True)
    subprocess.run(["createdb", "-T", "template0", DB], check=True)
    folder = os.path.join(REPO, "supabase", "migrations")
    for name in sorted(os.listdir(folder)):
        if name.endswith(".sql"):
            for args in (["-v", "before=" + name.split("_")[0], "-f", os.path.join(REPO, "supabase/tests/bootstrap.sql")],
                         ["-f", os.path.join(folder, name)]):
                subprocess.run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", DB, *args], check=True,
                               stdout=subprocess.DEVNULL)


class Proctor:
    def __init__(self, backend):
        self.b, self.token, self.session = backend, None, None

    def act(self, what):
        c = self.b.conn
        if what == "open":
            self.token = c.execute("select public.nz_demo_login('proctor')->>'token'").fetchone()[0]
            self.session = c.execute("select public.nz_session_open(%s, null, 'فيزياء 101', 'قاعة 3', 60)->>'id'",
                                     (self.token,)).fetchone()[0]
        elif what == "scan":
            row = c.execute("""select d.id from nazaha.devices d join nazaha.accounts a on a.id = d.account_id
                               where a.role = 'student' order by a.created_at desc limit 1""").fetchone()
            if row is None:
                return "no student"
            c.execute("""select nazaha.do_checkin(nazaha.auth(%s, array['proctor']), s, %s, null)
                         from nazaha.sessions s where s.id = %s""", (self.token, row[0], self.session))
        elif what in ("start", "end"):
            c.execute(f"select public.nz_session_{what}(%s, %s)", (self.token, self.session))
        return "ok"


def main():
    build()
    conn = psycopg.connect(dbname=DB, autocommit=True)
    conn.execute("""insert into nazaha.app_config(key, value) values ('demo_button', '{"enabled": true}')
                    on conflict (key) do update set value = excluded.value""")
    backend, lock = Backend(conn), threading.Lock()
    proctor = Proctor(backend)

    class Handler(http.server.BaseHTTPRequestHandler):
        def reply(self, status, body):
            data = body.encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if not self.path.startswith("/_proctor/"):
                return self.reply(404, "{}")
            with lock:
                try:
                    self.reply(200, json.dumps(proctor.act(self.path.split("/")[-1])))
                except psycopg.Error as e:
                    self.reply(500, json.dumps(str(e)))

        def do_POST(self):
            raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            if not self.path.startswith("/rest/v1/rpc/"):
                return self.reply(404, '{"message": "not here"}')
            with lock:
                self.reply(*backend.call(self.path.rsplit("/", 1)[1], json.loads(raw or b"{}")))

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 8787), Handler)
    print("ready", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
