#!/usr/bin/env python3
"""A tab group and a pin folder open and close with motion in the column.

Build first (`./build.sh`), then `python3 Tests/fold_motion.py`. In a hidden
probe, folded through the bench's `foldframes`, which answers each moving
row's edge frame by frame (FoldMotion.swift). The rows must come out from
under their heading and go back there, cut at the edge of what is under
them; the tab in front stays; a group taller than the window opens whole
before the column starts to scroll; and with Reduce animations on nothing
moves. No window is shown, moved or resized.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("fold-motion")


def group(**f): return sv.cmd({"do": "group", **f})
def pf(**f): return sv.cmd({"do": "pinfolder", **f})
def fold(**f): return sv.cmd({"do": "foldframes", **f})["edges"]
def visible(name): return next(g["visible"] for g in group()["groups"] if g["name"] == name)


def rows(edges):
    out = {}
    for id, gone, edge in edges: out.setdefault(id, []).append((gone, edge))
    return out


def middle(edges): return [g for _, g, _ in edges if 0.02 < g < 0.98]


def main():
    t = sv.T()
    try:
        sv.setup(**{"tabs.groups": True, "sidebar": True, "start.fresh": False})
        sv.launch()
        duke = [sv.page(f"duke{i}") for i in range(4)]
        group(id=duke[0], new=True, name="Duke")
        for id in duke[1:]: group(id=id, name="Duke")
        pins = [sv.page(f"pin{i}") for i in range(3)]
        front = sv.page("front")
        for id in pins + [front]: group(id=id, name="none")
        pf(action="on")
        for id in pins: pf(action="pin", id=id)
        pf(action="new", name="Folder", id=pins[0])
        pf(action="move", id=pins[1], folder="Folder")
        sv.sp("select", id=front); time.sleep(0.6)

        for kind, name, count in (("group", "Duke", 4), ("folder", "Folder", 2)):
            shut = rows(fold(**{kind: name}))
            t.ok(f"{name} closing: each of its rows moves, and no other", len(shut) == count, shut.keys())
            t.ok(f"{name} closing: through the frames between", len({round(g, 2) for g in middle([(0, *x) for r in shut.values() for x in r])}) >= 3, shut)
            t.ok(f"{name} closing: every row cut away to nothing", all(r[-1][0] > 0.98 and r[-1][1] <= 2 for r in shut.values()), shut)
            # The rows share one edge: at any moment, a step apart.
            first = sorted(r[0][1] for r in shut.values())
            t.ok(f"{name} closing: cut at one edge", len({round(b - a) for a, b in zip(first, first[1:])}) == 1, first)
            opened = rows(fold(**{kind: name}))
            t.ok(f"{name} opening: the same rows, from nothing", opened.keys() == shut.keys()
                 and all(r[0][0] > 0.7 and r[0][1] <= (1 - r[0][0]) * 30 * count + 2 for r in opened.values())
                 and middle([(0, *x) for r in opened.values() for x in r]),
                 {k: r[0] for k, r in opened.items()})

        # The tab in front keeps its row; the others go.
        sv.sp("select", id=duke[2]); time.sleep(0.4)
        shut = rows(fold(group="Duke"))
        t.ok("the tab in front stays while its group closes", visible("Duke") == [duke[2]] and duke[2] not in shut and len(shut) == 3,
             (visible("Duke"), shut.keys()))
        fold(group="Duke")
        sv.sp("select", id=front); time.sleep(0.4)

        # Clicked again before it is done: ends as last asked.
        group(name="Duke", fold=True); time.sleep(0.08); group(name="Duke", fold=True); time.sleep(0.6)
        t.ok("closed and opened again at once: open, all there", len(visible("Duke")) == 4, visible("Duke"))

        # Taller than the window: comes out first, scrolls after.
        for i in range(int(sv.cmd({"do": "columnscroll"})["height"] / 30)):
            group(id=sv.page(f"more{i}"), name="Duke")
        sv.sp("select", id=front); time.sleep(0.8)
        fold(group="Duke"); time.sleep(0.5)
        t.ok("closed: the column fits", not sv.cmd({"do": "columnscroll"})["scrolls"])
        out = fold(group="Duke")
        t.ok("opened past the window: its rows still come out", len(set(round(g, 2) for g in middle(out))) >= 3, len(out))
        time.sleep(0.5)
        c = sv.cmd({"do": "columnscroll"})
        t.ok("and then the column scrolls", c["scrolls"], c)
        fold(group="Duke"); time.sleep(0.5)

        sv.quit(); time.sleep(0.5)
        subprocess.run(["defaults", "write", sv.SUITE, "motion.instant", "-bool", "true"])
        sv.launch(); time.sleep(0.5)
        t.ok("Reduce animations: at once, nothing in between", not middle(fold(group="Duke")) and len(visible("Duke")) > 4)
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


main()
