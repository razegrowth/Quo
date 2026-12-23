"""Dia's spaces come over as spaces, not as profiles behind a menu.

Build first (`./build.sh`), then `python3 Tests/dia_spaces.py`. Dia gives
each space in its sidebar a Chromium profile named after it. A made-up Dia
with three of them — its first, "Outbound" with a pin and a tab group, and
"Side" with nothing in it — is brought in through the same call the sheet
makes: the first into the space there is, the others each into a space of
their own with their own sign-ins and history, and no profile made. Brought
in again, nothing doubles. Nothing here reads a real browser's data.
"""
import json
import sqlite3
import struct
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("dia-spaces")


def frame(command, body): return struct.pack("<HB", len(body) + 1, command) + body
def text(s, wide=False):
    raw = s.encode("utf-16-le" if wide else "utf-8")
    return struct.pack("<i", len(s) if wide else len(raw)) + raw + b"\0" * (-len(raw) % 4)
def pickle(body): return struct.pack("<I", len(body)) + body


def session(tabs, groups):
    """A Chromium session file: [(url, title, pinned, group)] in one window."""
    out = b"SNSS" + struct.pack("<i", 3) + frame(9, struct.pack("<ii", 1, 0))
    for n, (url, title, pinned, group) in enumerate(tabs):
        tab = 10 + n
        out += frame(0, struct.pack("<ii", 1, tab)) + frame(2, struct.pack("<ii", tab, n))
        out += frame(6, pickle(struct.pack("<ii", tab, 0) + text(url) + text(title, wide=True)))
        out += frame(7, struct.pack("<ii", tab, 0))
        if pinned: out += frame(12, struct.pack("<iB3x", tab, 1))
        if group: out += frame(25, struct.pack("<i4xQQB7x", tab, group, group, 1))
    for token, name in groups.items():
        out += frame(27, pickle(struct.pack("<QQ", token, token) + text(name, wide=True) + struct.pack("<ii", 0, 0)))
    return out


SPACES = {
    # folder: (name, bookmarks, places, tabs, groups)
    "Default": ("Home", [("Mine", "https://mine.example.com/")], ["https://mine.example.com/"],
                [("https://mine.example.com/", "Mine", False, None)], {}),
    "Profile 1": ("Outbound", [("Leads", "https://leads.example.com/")],
                  ["https://leads.example.com/", "https://mail.example.com/"],
                  [("https://mail.example.com/", "Mail", True, None),
                   ("https://one.example.com/", "One", False, 7), ("https://two.example.com/", "Two", False, 7),
                   ("https://loose.example.com/", "Loose", False, None)], {7: "Campaign"}),
    "Profile 2": ("Side", [], [], [], {}),
}


def dia(spaces=SPACES):
    root = Path(f"{sv.SUPPORT}/Import/Dia/User Data")
    for folder, (name, marks, places, tabs, groups) in spaces.items():
        profile = root / folder
        (profile / "Sessions").mkdir(parents=True, exist_ok=True)
        if marks:
            children = [{"type": "url", "name": t, "url": u} for t, u in marks]
            (profile / "Bookmarks").write_text(json.dumps({"roots": {"bookmark_bar": {"children": children}}}))
        db = sqlite3.connect(profile / "History")
        db.execute("CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, visit_count INTEGER,"
                   " typed_count INTEGER, last_visit_time INTEGER, hidden INTEGER)")
        for n, url in enumerate(places):
            db.execute("INSERT INTO urls (url, title, visit_count, typed_count, last_visit_time, hidden)"
                       " VALUES (?, ?, 3, 0, ?, 0)", (url, url, 13_300_000_000_000_000 + n))
        db.commit(); db.close()
        (profile / "Sessions" / "Session_13300000000000000").write_bytes(session(tabs, groups))
    cache = {folder: {"name": s[0]} for folder, s in spaces.items()}
    (root / "Local State").write_text(json.dumps({"profile": {"info_cache": cache, "last_used": "Default"}}))


# Its first space goes by another name than the space in use here, and a
# later one by that very name.
SWAPPED = {
    "Default": ("Work", [], ["https://work.example.com/"], [("https://work.example.com/", "Work page", False, None)], {}),
    "Profile 1": ("Personal", [], ["https://own.example.com/"], [("https://own.example.com/", "Own page", False, None)], {}),
}


def in_use(t):
    """Into a browser already used: nothing lands in a space of another name."""
    sv.setup()
    dia(SWAPPED)
    sv.launch()
    sv.page("mine")
    got = sv.cmd({"do": "import", "from": "Dia", "what": ["profiles", "profile-history"]}).get("spaces-taken") or {}
    seen = sv.cmd({"do": "space", "action": "state"})
    t.ok("in use: Work beside Personal, once each", sorted(seen["every"]) == ["Personal", "Work"], (got, seen["every"]))
    sv.quit(); time.sleep(1)
    spaces = {s["name"]: s["id"] for s in saved("spaces.json")}
    def urls(name):
        id = spaces.get(name)
        return [x["url"] for x in sv.session(None if id == sv.FIRST_SPACE else id)["tabs"]] if id else []
    t.ok("in use: Personal has its own tab, and none of Work's",
         any("own." in u for u in urls("Personal")) and not any("work." in u for u in urls("Personal")), (urls("Personal"), urls("Work")))
    t.ok("in use: Work's tab in Work", any("work." in u for u in urls("Work")), urls("Work"))


def saved(name): return json.loads(Path(f"{sv.SUPPORT}/{name}").read_text())


def main():
    t = sv.T()
    try:
        sv.setup()
        dia()
        sv.launch()
        what = ["profiles", "profile-bookmarks", "profile-history"]
        out = sv.cmd({"do": "import", "from": "Dia", "what": what})
        got = out.get("spaces-taken") or {}
        t.ok("Dia's three spaces, by name", got.get("names") == ["Home", "Outbound", "Side"], out)
        t.ok("two made, the first in the space there was", got.get("made") == 2, got)
        t.ok("no profile made for them", out.get("profilesHere") == ["Personal"], out.get("profilesHere"))
        t.ok("Outbound's pin and tabs, in their group",
             (got.get("pins"), got.get("tabs"), got.get("groups")) == (1, 4, 1), got)
        t.ok("bookmarks and history", (got.get("bookmarks"), got.get("places")) == (2, 3), got)

        seen = sv.cmd({"do": "space", "action": "state"})
        t.ok("spaces are on, in Dia's order", seen["on"] and seen["every"] == ["Home", "Outbound", "Side"], seen["every"])
        shared = {s["name"]: s["shared"] for s in seen["spaces"]}
        t.ok("each new one with sign-ins of its own", shared["Outbound"] is False and shared["Side"] is False, shared)

        again = sv.cmd({"do": "import", "from": "Dia", "what": what}).get("spaces-taken") or {}
        t.ok("brought again, nothing doubles",
             all(again.get(k) == 0 for k in ("made", "bookmarks", "pins", "tabs", "groups")), again)

        sv.quit(); time.sleep(1)
        spaces = {s["name"]: s for s in saved("spaces.json")}
        t.ok("kept through quitting, once each", sorted(spaces) == ["Home", "Outbound", "Side"], spaces)
        outbound = spaces["Outbound"]["id"]
        row = saved(f"session-{outbound}.json")
        urls = [x["url"] for x in row["tabs"]]
        t.ok("Outbound's tabs in Outbound", [u for u in urls if "one." in u or "two." in u or "loose." in u]
             and not [u for u in urls if "mine." in u], urls)
        groups = {g["id"]: g["name"] for g in row.get("groups") or []}
        t.ok("two of them in Campaign",
             [x["url"] for x in row["tabs"] if groups.get(x.get("groupID")) == "Campaign"]
             == ["https://one.example.com/", "https://two.example.com/"], row)
        t.ok("its history its own", "leads.example.com" in Path(f"{sv.SUPPORT}/history-space-{outbound}.json").read_text()
             and "leads.example.com" not in Path(f"{sv.SUPPORT}/history.json").read_text())
        marks = saved("bookmarks.json")
        text_ = json.dumps(marks)
        t.ok("its bookmarks in a folder of its name", "Outbound" in text_ and "leads.example.com" in text_, marks)
        sv.finish()
        in_use(t)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
