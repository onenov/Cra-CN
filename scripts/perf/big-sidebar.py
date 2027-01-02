#!/usr/bin/env python3
"""big-sidebar.py <page address> <sidebar.json>: 500 tabs in five spaces (20 pinned and 80 in Today each), as a long-time
user's sidebar has them, none of them loaded yet. The same file every time (scripts/perf/bench.sh's "actions" and "feel")."""
import json
import sys

MADE = "2026-11-01T08:00:00Z"
COLORS = ["#8389FF", "#FF8A83", "#4FB477", "#E0A030", "#3FA7D6"]


def uuid(kind, n):
    return f"{kind}0000000-0000-0000-0000-{n:012d}"


def sidebar(page, spaces=5, pinned=20, today=80):
    out = {"version": 1, "spaceOrder": [uuid("A", s) for s in range(spaces)], "spaces": [], "items": []}
    number = 0
    for s in range(spaces):
        rows = {"favorites": 0, "pinned": pinned, "today": today}
        boxes = {name: uuid("C", s * 10 + i) for i, name in enumerate(rows)}
        color = COLORS[s % len(COLORS)]
        out["spaces"].append({"id": uuid("A", s), "title": f"Space {s + 1}", "emoji": "🌙", "createdAt": MADE,
                              "theme": {"colors": [color, color], "appearance": "light", "intensity": 0.5, "noise": 0, "solid": True},
                              **{f"{name}ContainerID": box for name, box in boxes.items()}})
        for name, count in rows.items():
            tabs = [uuid("E", number + i) for i in range(count)]
            out["items"].append({"id": boxes[name], "children": tabs, "isUnread": False, "createdAt": MADE,
                                 "data": {"container": {"_0": {name: {"spaceID": uuid("A", s)}}}}})
            for tab in tabs:
                out["items"].append({"id": tab, "parentID": boxes[name], "children": [], "isUnread": False, "createdAt": MADE,
                                     "data": {"tab": {"_0": {"url": f"{page}?n=s{number}", "savedTitle": f"Saved page number {number}",
                                                             "timeLastActiveAt": "2099-01-01T08:00:00Z"}}}})
                number += 1
    return out


if __name__ == "__main__":
    with open(sys.argv[2], "w") as f:
        json.dump(sidebar(sys.argv[1]), f, ensure_ascii=False)
