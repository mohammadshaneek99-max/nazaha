"""Opens docs/admin/index.html in headless Chromium against a local database.

Every call the page makes to the hosted backend is answered here from Postgres as role anon, the way
PostgREST would. Any other outside host is refused, so nothing leaves the machine."""
import functools
import http.server
import json
import os
import threading

import psycopg
from playwright.sync_api import sync_playwright

# Counts requests in flight so a check can wait for the page instead of sleeping.
INIT_SCRIPT = """
window.__printed = 0; window.print = () => { window.__printed++ };
window.__busy = 0;
const realFetch = window.fetch;
window.fetch = (...a) => { window.__busy++; return realFetch(...a).finally(() => { window.__busy-- }) };
"""


class Backend:
    def __init__(self, conn):
        self.conn = conn
        self.failed = []
        self._signatures = {}

    def _signature(self, fn):
        if fn not in self._signatures:
            row = self.conn.execute(
                """select proargnames,
                          (select array_agg(format_type(t, null) order by o)
                           from unnest(proargtypes) with ordinality x(t, o))
                   from pg_proc p join pg_namespace n on n.oid = pronamespace
                   where nspname = 'public' and proname = %s""", (fn,)).fetchone()
            self._signatures[fn] = None if row is None else dict(zip(row[0] or [], row[1] or []))
        return self._signatures[fn]

    def call(self, fn, args):
        status, body = self._call(fn, args)
        if status != 200:
            self.failed.append((fn, status, body))
        return status, json.dumps(body, ensure_ascii=False, default=str)

    def _call(self, fn, args):
        types = self._signature(fn)
        if types is None:
            return 404, {"message": f"no function {fn}"}
        parts, values = [], []
        for name, value in args.items():
            if name not in types:
                return 404, {"message": f"no argument {name} in {fn}"}
            parts.append(f"{name} => %s::{types[name]}")
            values.append(_to_text(value))
        try:
            with self.conn.transaction():
                self.conn.execute("set local role anon")
                row = self.conn.execute(f"select to_jsonb(public.{fn}({', '.join(parts)}))", values).fetchone()
            return 200, row[0]
        except psycopg.Error as e:
            return 400, {"message": e.diag.message_primary or str(e), "code": e.sqlstate}


def _to_text(value):
    if value is None:
        return None
    if isinstance(value, (dict, list)):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, bool):
        return str(value).lower()
    return str(value)


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def _serve(docs):
    handler = functools.partial(_QuietHandler, directory=docs)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


class Panel:
    def __init__(self, backend, docs, session, shots=None, width=1366, height=800):
        self.backend = backend
        self.shots = shots
        self.server = _serve(docs)
        self.origin = f"http://127.0.0.1:{self.server.server_address[1]}/"
        self.playwright = sync_playwright().start()
        self.browser = self.playwright.chromium.launch()
        self.context = self.browser.new_context(
            viewport={"width": width, "height": height}, locale="ar-JO", timezone_id="Asia/Amman")
        self.page = self.context.new_page()
        self.errors, self.dialogs = [], []
        self.accept_dialogs = True
        self.page.on("pageerror", lambda e: self.errors.append(str(e)))
        self.page.on("console", self._on_console)
        self.page.on("dialog", self._on_dialog)
        self.context.route("**/*", self._route)
        stored = "".join(f"sessionStorage.setItem({json.dumps(k)}, {json.dumps(v)});" for k, v in session.items())
        self.page.add_init_script(INIT_SCRIPT + stored)

    def _on_console(self, message):
        # ERR_FAILED is Chromium reporting a host that _route refused.
        if message.type == "error" and "ERR_FAILED" not in message.text:
            self.errors.append("console: " + message.text[:200])

    def _on_dialog(self, dialog):
        self.dialogs.append(dialog.message)
        dialog.accept() if self.accept_dialogs else dialog.dismiss()

    def _route(self, route):
        url = route.request.url
        if url.startswith(self.origin):
            return route.continue_()
        if "/rest/v1/rpc/" not in url:
            return route.abort()
        cors = {"access-control-allow-origin": "*", "access-control-allow-headers": "*"}
        if route.request.method == "OPTIONS":
            return route.fulfill(status=200, headers=cors)
        status, body = self.backend.call(url.rsplit("/", 1)[1], json.loads(route.request.post_data or "{}"))
        route.fulfill(status=status, content_type="application/json", body=body, headers=cors)

    def open(self):
        self.page.goto(self.origin + "admin/")
        self.settle()

    def go(self, name):
        self.page.evaluate("p => go(p)", name)
        self.settle()

    def settle(self):
        """Returns once the page has no request in flight and has had time to draw."""
        self.page.wait_for_timeout(150)
        # Polled from here: the page's content security policy refuses Playwright's in-page polling.
        for _ in range(300):
            if self.page.evaluate("window.__busy") == 0:
                break
            self.page.wait_for_timeout(50)
        else:
            raise TimeoutError("the page still had a request in flight after 15 seconds")
        self.page.wait_for_timeout(150)

    def filter(self, text, box="input.filter"):
        self.page.fill(box, text)
        self.page.wait_for_timeout(600)
        self.settle()

    def visible_rows(self):
        return self.page.evaluate("[...document.querySelectorAll('#main tbody tr')].filter(r => !r.hidden).length")

    def text(self, selector="#main"):
        return self.page.inner_text(selector)

    def shot(self, name):
        if self.shots:
            self.page.screenshot(path=os.path.join(self.shots, name + ".png"), full_page=True)

    def close(self):
        self.browser.close()
        self.playwright.stop()
        self.server.shutdown()
