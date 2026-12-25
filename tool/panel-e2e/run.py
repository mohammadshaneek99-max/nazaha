#!/usr/bin/env python3
"""Checks the university and owner panel end to end.

Builds a scratch database from the migration files (tool/test-db.sh), seeds one university, then:
the page script must parse, the student-file reader must pass its unit tests, and every page must work
in headless Chromium. Exits non-zero if any check fails. Connection: PGHOST, PGPORT, PGUSER."""
import argparse
import os
import pathlib
import re
import subprocess
import sys
import tempfile

import psycopg

from harness import Backend, Panel

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent.parent
PAGE = REPO / "docs" / "admin" / "index.html"
PAGES = ["overview", "proctors", "devices", "exams", "students", "sessions", "appeals", "reports", "billing",
         "log", "owner"]

failures = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name, detail if not ok else "")
    if not ok:
        failures.append(name)


def script_parses():
    inline = re.findall(r"<script>(.*?)</script>", PAGE.read_text(encoding="utf-8"), re.S)
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / "panel.js"
        path.write_text("\n".join(inline), encoding="utf-8")
        result = subprocess.run(["node", "--check", str(path)], capture_output=True, text=True)
    check("script: the page script parses", inline and result.returncode == 0, result.stderr[-400:])


def import_unit_tests():
    result = subprocess.run(["node", "--test", str(HERE / "import.test.mjs")], capture_output=True, text=True)
    check("import: student file reader unit tests", result.returncode == 0, result.stdout[-1500:])


def every_page(panel):
    for name in PAGES:
        panel.go(name)
        check(f"{name}: page draws", len(panel.text().strip()) > 0)
        panel.shot(name)
    sources = panel.page.evaluate("[...document.scripts].map(s => s.src)")
    check("script: nothing loaded from another host", all(s == "" or s.startswith(panel.origin) for s in sources),
          sources)


def proctors(panel):
    panel.go("proctors")
    total = panel.visible_rows()
    panel.filter("عميد")
    check("proctors: search narrows the list", total >= 4 and panel.visible_rows() == 1, (total, panel.visible_rows()))
    panel.filter("المدير الاول")
    check("proctors: search ignores hamza and matches two words", panel.visible_rows() == 1, panel.visible_rows())
    panel.filter("")
    check("proctors: clearing the search shows everyone", panel.visible_rows() == total)


def sessions(panel, ended):
    panel.go("sessions")
    total = panel.visible_rows()
    panel.filter("فيزياء", "#ssq")
    check("sessions: search by course", total == 2 and panel.visible_rows() == 1, (total, panel.visible_rows()))
    panel.filter("رياضيات المراقب", "#ssq")
    check("sessions: search by course and proctor together", panel.visible_rows() == 1, panel.visible_rows())
    panel.filter("", "#ssq")
    panel.page.evaluate("id => printRecord(id)", str(ended))
    panel.settle()
    record = panel.text("#print")
    check("sessions: the record prints with its title", "محضر جلسة امتحان" in record)
    check("sessions: the record carries its verification link", "verify.html" in record)


def students(panel, conn, institution):
    panel.go("students")
    panel.page.evaluate("importDialog()")
    panel.page.set_input_files("#iFile", str(HERE / "registrar.csv"))
    panel.page.click("#iGo")
    panel.settle()
    rows = conn.execute(
        """select university_number, full_name, faculty, email from nazaha.accounts
           where institution_id = %s and university_number in ('9101', '9102') order by 1""", (institution,)).fetchall()
    check("students: a registrar file imports into the right columns",
          rows == [("9101", "ريم خالد", "هندسة", "reem@pb.test"), ("9102", "أحمد سعيد", "هندسة", None)], rows)
    check("students: the first row was shown for confirmation",
          any("9101" in d and "ريم خالد" in d for d in panel.dialogs), panel.dialogs)

    student = conn.execute(
        "select id from nazaha.accounts where institution_id = %s and university_number = '9101'",
        (institution,)).fetchone()[0]

    def active():
        return conn.execute("select active from nazaha.accounts where id = %s", (student,)).fetchone()[0]

    panel.page.evaluate("id => studentProfile(id)", str(student))
    panel.settle()
    check("students: the profile offers to stop the student", panel.page.query_selector("text=إيقاف الطالب") is not None)
    panel.accept_dialogs = False
    panel.page.click("text=إيقاف الطالب")
    panel.settle()
    check("students: a cancelled stop keeps the student active", active() is True)
    panel.accept_dialogs = True
    panel.page.click("text=إيقاف الطالب")
    panel.settle()
    check("students: a confirmed stop deactivates the student",
          active() is False and panel.page.query_selector("text=إعادة تفعيل الطالب") is not None)
    panel.page.click("text=إعادة تفعيل الطالب")
    panel.settle()
    check("students: the student can be restored", active() is True)


def late_alert(panel, conn, ended):
    """An alert nobody decided on, long after the end: the admin settles it, with a reason."""
    conn.execute("""update nazaha.sessions set ended_at = now() - interval '2 hours' where id = %s""", (ended,))
    account = conn.execute(
        """update nazaha.session_students set alert = 'exit_attempt', alert_at = now(), violation = false
           where session_id = %s and account_id = (select id from nazaha.accounts where university_number = '9001')
           returning account_id""", (ended,)).fetchone()[0]

    def row():
        return conn.execute("select alert, excused from nazaha.session_students where session_id = %s and account_id = %s",
                            (ended, account)).fetchone()

    conn.execute("delete from nazaha.appeals where session_id = %s and account_id = %s", (ended, account))
    panel.page.evaluate("id => sessionDetail(id)", str(ended))
    panel.settle()
    check("late alert: shown on the exam page", "تنبيهات بلا قرار" in panel.text())
    panel.shot("late-alert")
    panel.page.click("text=قبول عذر")
    panel.page.click("#lateSave")
    panel.settle()
    check("late alert: no decision without a reason", row() == ("exit_attempt", False), row())
    panel.page.fill("#lateNote", "النت كان مقطوع")
    panel.shot("late-alert-reason")
    panel.page.click("#lateSave")
    panel.settle()
    check("late alert: the decision is saved", row() == (None, True), row())
    check("late alert: gone from the page", "تنبيهات بلا قرار" not in panel.text())


def narrow_screen(panel):
    size = panel.page.viewport_size
    panel.page.set_viewport_size({"width": 320, "height": 700})
    for name in ("proctors", "log", "appeals"):
        panel.go(name)
        over = panel.page.evaluate("""[...document.querySelectorAll('.head button')]
            .filter(b => { const r = b.getBoundingClientRect(); return r.left < 0 || r.right > innerWidth }).length""")
        check(f"narrow: {name} buttons fit a small phone", over == 0, over)
    panel.page.set_viewport_size(size)


def browser_checks(db, shots):
    with psycopg.connect(dbname=db, autocommit=True) as conn:
        conn.execute((HERE / "seed.sql").read_text(encoding="utf-8"))
        institution, ended, admin_token, owner_token, admin_me = conn.execute(
            "select institution, ended_session, admin_token, owner_token, admin_me from seeded").fetchone()
        backend = Backend(conn)
        panel = Panel(backend, str(REPO / "docs"), shots=shots, session={
            "nz_admin_token": admin_token, "nz_admin_me": admin_me, "nz_owner_token": owner_token})
        try:
            panel.open()
            every_page(panel)
            proctors(panel)
            sessions(panel, ended)
            students(panel, conn, institution)
            late_alert(panel, conn, ended)
            narrow_screen(panel)
            check("no page errors", not panel.errors, panel.errors[:3])
            check("no failed server calls", not backend.failed, backend.failed[:3])
        finally:
            panel.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--shots", metavar="DIR", help="save a screenshot of every page in DIR")
    args = parser.parse_args()
    if args.shots:
        os.makedirs(args.shots, exist_ok=True)

    script_parses()
    import_unit_tests()

    db = f"nazaha_panel_{os.getpid()}"
    try:
        subprocess.run([str(REPO / "tool" / "test-db.sh")], env={**os.environ, "TEST_DB": db, "KEEP_DB": "1"},
                       check=True)
        browser_checks(db, args.shots)
    finally:
        subprocess.run(["dropdb", "--if-exists", db], check=True)

    print(f"panel: {len(failures)} failed" if failures else "panel: all checks passed")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
