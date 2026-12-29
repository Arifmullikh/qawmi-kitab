#!/usr/bin/env python3
"""Build catalog.json from the GitHub Releases of this repo + jamats.json.
Run locally:  GITHUB_TOKEN=... python3 scripts/build_catalog.py
"""
import json, os, re, unicodedata, urllib.request
from datetime import datetime, timezone

REPO = os.environ.get("GITHUB_REPOSITORY", "Arifmullikh/qawmi-kitab")
TOKEN = os.environ.get("GITHUB_TOKEN", "")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def api(url):
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "qawmi-kitab-catalog"})
    if TOKEN: req.add_header("Authorization", f"Bearer {TOKEN}")
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r), r.headers.get("Link", "")

def all_releases():
    out, url = [], f"https://api.github.com/repos/{REPO}/releases?per_page=100"
    while url:
        page, link = api(url); out += page
        m = re.search(r'<([^>]+)>;\s*rel="next"', link); url = m.group(1) if m else None
    return out

SHARH = ("শরাহ", "শরহ", "ব্যাখ্যা", "হাশিয়া", "নোট", "প্রশ্নোত্তর", "সমাধান")
BANGLA = re.compile(r"[\u0980-\u09E5\u09F0-\u09FF]")
ARABIC = re.compile(r"[\u0620-\u064A\u066E-\u06D3\u06FA-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]")

def strip_pdf(s):
    return re.sub(r"\.pdf$", "", s, flags=re.I)

def main():
    jam = json.load(open(os.path.join(ROOT, "jamats.json"), encoding="utf-8"))
    path = os.path.join(ROOT, "catalog.json")
    # The previous catalog preserves the titles and classification of existing books.
    if not os.path.exists(path):
        raise RuntimeError("catalog.json is missing; restore it from git history before rebuilding.")
    previous = json.load(open(path, encoding="utf-8"))
    saved = {}
    for j in previous["jamats"]:
        for b in j["books"]:
            for p in b["parts"]:
                saved[(j["tag"], p["url"])] = (b, p)

    rel = {r["tag_name"]: r for r in all_releases() if not r.get("draft")}
    order = [j["tag"] for j in jam["jamats"]]
    extra = [t for t in rel if t not in order]
    jams = jam["jamats"] + [{"order": len(order) + i + 1, "tag": t, "name_bn": rel[t]["name"] or t,
                            "name_en": t, "group": "takhassus" if t.startswith("takhassus") else "marhala"}
                           for i, t in enumerate(extra)]
    total_files = total_size = 0
    out_j = []
    for j in jams:
        r = rel.get(j["tag"]); books = {}
        for a in (r or {}).get("assets", []):
            if a.get("state") != "uploaded" or not a["name"].lower().endswith(".pdf"): continue
            n = a["name"]
            old_book, old_part = saved.get((j["tag"], a["browser_download_url"]), (None, None))
            label = a.get("label") or ""
            if label:
                title = strip_pdf(label)
            elif old_book:
                title = old_book["title"]
            else:
                title = strip_pdf(n)

            if old_book and old_book["title"] == title:
                typ, lang = old_book["type"], old_book["lang"]
            else:
                normalized = unicodedata.normalize("NFC", title)
                typ = "sharh" if any(unicodedata.normalize("NFC", w) in normalized for w in SHARH) else "matn"
                lang = "bn" if BANGLA.search(normalized) else "ar" if ARABIC.search(normalized) else None

            if not label and not old_book and n.lower() == "default.pdf":
                print(f'::warning::{j["tag"]}/{n}: The original file name was lost. Upload using Upload-Kitab.bat.')

            book_id = old_book["id"] if old_book else f'{j["tag"]}/{n}'
            b = books.setdefault(book_id, {"id": book_id, "type": typ, "title": title,
                                          "lang": lang, "size": 0, "parts": []})
            b["parts"].append({"name": n, "part": old_part["part"] if old_part else 1, "size": a["size"],
                               "url": a["browser_download_url"], "updated_at": a["updated_at"]})
            b["size"] += a["size"]; total_files += 1; total_size += a["size"]
        bl = sorted(books.values(), key=lambda b: (b["type"] != "matn", b["id"]))
        for b in bl: b["parts"].sort(key=lambda p: p["part"])
        out_j.append({**j, "release_url": r["html_url"] if r else None, "book_count": len(bl),
                      "matn_count": sum(b["type"] == "matn" for b in bl), "sharh_count": sum(b["type"] == "sharh" for b in bl), "books": bl})
    cat = {"schema": 2, "repo": REPO, "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
           "total_files": total_files, "total_size": total_size, "groups": jam.get("groups", {}), "jamats": out_j}
    old = dict(previous); old.pop("generated_at", None)
    new = dict(cat); new.pop("generated_at")
    if old == new:
        print("catalog unchanged"); return
    with open(path, "w", encoding="utf-8") as f:
        json.dump(cat, f, ensure_ascii=False, indent=1)
    print(f"catalog.json written: {total_files} files, {total_size/1e9:.2f} GB")

if __name__ == "__main__":
    main()
