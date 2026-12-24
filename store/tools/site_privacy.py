#!/usr/bin/env python3
"""
Builds the public privacy pages of the site from the policy in docs/, so the two never drift:
  docs/privacy.html    -> site/privacy.html
  docs/privacy.en.html -> site/en/privacy.html
Usage, after any edit to the policy:  python3 store/tools/site_privacy.py
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SITE = "https://nazaha.unimate.my"

PAGES = {
    "ar": dict(
        source="docs/privacy.html", target="site/privacy.html", path="/privacy.html", assets="", dir="rtl",
        font="plex-arabic-400", title="سياسة الخصوصية – نزاهة", brand="نزاهة", home="نزاهة، الصفحة الرئيسية",
        description="سياسة خصوصية تطبيق نزاهة: ما يُسجَّل وقت الامتحان، وما لا يُسجَّل أبداً، ومن يراه، وكم يُحفظ، وكيف تحذف حسابك.",
        skip="انتقل إلى المحتوى", nav="روابط النظام",
        other=("en", "ltr", "/en/privacy.html", "English"),
        links=(("support.html", "الدعم"), ("delete-account.html", "حذف الحساب"), ("privacy.html", "سياسة الخصوصية")),
        more='للدعم راجع صفحة <a href="support.html">الدعم</a>، ولحذف حسابك صفحة <a href="delete-account.html">حذف الحساب</a>.',
    ),
    "en": dict(
        source="docs/privacy.en.html", target="site/en/privacy.html", path="/en/privacy.html", assets="../", dir="ltr",
        font="plex-latin-400", title="Privacy policy – Nazaha", brand="Nazaha", home="Nazaha, home",
        description="Privacy policy of the Nazaha exam-integrity app: what is recorded during an exam, what is never recorded, who sees it, how long it is kept and how to delete your account.",
        skip="Skip to content", nav="System links",
        other=("ar", "rtl", "/privacy.html", "العربية"),
        links=(("support.html", "Support"), ("delete-account.html", "Delete account"), ("privacy.html", "Privacy policy")),
        more='For help see <a href="support.html">Support</a>; to delete your account see <a href="delete-account.html">Delete account</a>.',
    ),
}

SHELL = """<!doctype html>
<html lang="{lang}" dir="{dir}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<meta name="description" content="{description}">
<meta name="theme-color" content="#020d2b">
<link rel="canonical" href="{site}{path}">
<link rel="alternate" hreflang="ar" href="{site}/privacy.html">
<link rel="alternate" hreflang="en" href="{site}/en/privacy.html">
<link rel="icon" href="{assets}img/favicon.png" type="image/png">
<link rel="preload" href="{assets}fonts/{font}.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="{assets}css/base.css">
<link rel="stylesheet" href="{assets}css/page.css">
</head>
<body class="doc">
<a class="skip" href="#main">{skip}</a>
<header class="top">
  <a class="brand" href="./" aria-label="{home}"><img src="{assets}img/mark.webp" width="36" height="36" alt=""><span>{brand}</span></a>
  <div class="top-end"><a class="lang" href="{other_href}" lang="{other_lang}" hreflang="{other_lang}">{other_name}</a></div>
</header>
<main id="main" class="page">
{heading}
<p class="intro">{updated}</p>
{body}
<p>{more}</p>

</main>
<footer class="foot">
  <div class="wrap foot-in">
    <a class="brand" href="./"><img src="{assets}img/mark.webp" width="36" height="36" alt="" loading="lazy"><span>{brand}</span></a>
    <nav aria-label="{nav}">{links}</nav>
  </div>
</footer>
</body>
</html>
"""


def build(lang, page):
    with open(os.path.join(ROOT, page["source"]), encoding="utf-8") as f:
        source = f.read()
    m = re.search(r"(<h1>.*?</h1>)\s*<p>(.*?) · <a [^>]*>[^<]*</a></p>\s*(.*?)\s*</body>", source, re.S)
    if not m:
        raise SystemExit(f"{page['source']}: the heading, date line or body was not found")
    heading, updated, body = m.groups()
    # `.wrap` is the site's page-width container; the policy uses the name for a scrolling table box.
    body = body.replace('<div class="wrap">', '<div class="scroll">')
    if re.search(r'href="(?!mailto:|https://|#)', body):
        raise SystemExit(f"{page['source']}: a relative link would break on the site")
    other_lang, _, other_href, other_name = page["other"]
    html = SHELL.format(
        lang=lang, site=SITE, heading=heading, updated=updated, body=body,
        other_lang=other_lang, other_href=other_href, other_name=other_name,
        links="".join(f'<a href="{href}">{text}</a>' for href, text in page["links"]),
        **{k: v for k, v in page.items() if k not in ("source", "target", "other", "links")},
    )
    with open(os.path.join(ROOT, page["target"]), "w", encoding="utf-8", newline="\n") as f:
        f.write(html)
    print(page["target"])


if __name__ == "__main__":
    for lang, page in PAGES.items():
        build(lang, page)
