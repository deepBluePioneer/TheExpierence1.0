"""Draw docs/MuseumPlan.svg from src/ServerStorage/Level/MuseumPlan.lua.

Every room box (its floor), the 2-thick walls round it, its doorways as gaps,
the Great Court and the Reading Room drum with its upper ring, on the 2-stud
grid (a faint line every 10 studs, labelled every 50). North (-Z) is up.

Run from the repo root after changing the plan:
    python3 tools/plan_svg.py
"""

import math
import re

PLAN = "src/ServerStorage/Level/MuseumPlan.lua"
OUT = "docs/MuseumPlan.svg"
SCALE = 1.7  # pixels per stud
PAD = 40
WALL = 2
WIDE = 14
LEGEND_W = 300

src = open(PLAN).read()
body = src[src.index("Plan.ROOMS = {") :]
body = body[: body.index("\n}\n")]


def num(pattern, text, default=None):
    m = re.search(pattern, text)
    return float(m.group(1)) if m else default


rooms = []
starts = [m.start() for m in re.finditer(r'name = "\w+"', body)]
for chunk in [body[a:b] for a, b in zip(starts, starts[1:] + [len(body)])]:
    name = re.search(r'name = "(\w+)"', chunk)
    if not name:
        continue
    room = {
        "name": name.group(1),
        "x0": num(r"x0 = (-?[\d.]+)", chunk),
        "x1": num(r"x1 = (-?[\d.]+)", chunk),
        "z0": num(r"z0 = (-?[\d.]+)", chunk),
        "z1": num(r"z1 = (-?[\d.]+)", chunk),
        "open": re.findall(r'"([NSEW])"', m.group(1)) if (m := re.search(r"open = \{([^}]*)\}", chunk)) else [],
        "doors": [],
    }
    for d in re.finditer(r"\{ side = \"([NSEW])\", at = (-?[\d.]+)([^}]*)\}", chunk):
        w = re.search(r"width = (\w+)", d.group(3))
        width = ({"DOOR": 10, "WIDE": 14}.get(w.group(1)) or float(w.group(1))) if w else WIDE
        room["doors"].append((d.group(1), float(d.group(2)), width))
    if room["x0"] is not None:
        rooms.append(room)

drum = re.search(r"Plan.DRUM = \{ center = Vector3.new\((-?[\d.]+), (-?[\d.]+), (-?[\d.]+)\), radius = ([\d.]+), height = ([\d.]+), ring = ([\d.]+)", src)
dx, dz, dr, ring = float(drum.group(1)), float(drum.group(3)), float(drum.group(4)), float(drum.group(6))

x_lo = min(r["x0"] for r in rooms) - 10
x_hi = max(r["x1"] for r in rooms) + 10
z_lo = min(r["z0"] for r in rooms) - 10
z_hi = max(r["z1"] for r in rooms) + 10
W = int((x_hi - x_lo) * SCALE + 2 * PAD + LEGEND_W)
H = int((z_hi - z_lo) * SCALE + 2 * PAD)


def X(x):
    return round(PAD + (x - x_lo) * SCALE, 1)


def Z(z):
    return round(PAD + (z - z_lo) * SCALE, 1)


out = [
    f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="Helvetica, Arial, sans-serif">',
    '<rect width="100%" height="100%" fill="#faf8f2"/>',
]
# grid: a line every 10 studs, labelled every 50
for x in range(int(math.ceil(x_lo / 10) * 10), int(x_hi) + 1, 10):
    major = x % 50 == 0
    out.append(f'<line x1="{X(x)}" y1="{PAD}" x2="{X(x)}" y2="{H - PAD}" stroke="{"#e3dccb" if major else "#f0ebdf"}" stroke-width="1"/>')
    if major:
        out.append(f'<text x="{X(x)}" y="{PAD - 6}" font-size="9" fill="#a39b85" text-anchor="middle">x {x}</text>')
for z in range(int(math.ceil(z_lo / 10) * 10), int(z_hi) + 1, 10):
    major = z % 50 == 0
    out.append(f'<line x1="{PAD}" y1="{Z(z)}" x2="{W - PAD - LEGEND_W}" y2="{Z(z)}" stroke="{"#e3dccb" if major else "#f0ebdf"}" stroke-width="1"/>')
    if major:
        out.append(f'<text x="{PAD - 4}" y="{Z(z) + 3}" font-size="9" fill="#a39b85" text-anchor="end">z {z}</text>')

corridor = lambda n: "Corridor" in n
# walls (the ring round each box), then floors on top, then doorway gaps
for r in rooms:
    out.append(f'<rect x="{X(r["x0"] - WALL)}" y="{Z(r["z0"] - WALL)}" width="{round((r["x1"] - r["x0"] + 2 * WALL) * SCALE, 1)}" height="{round((r["z1"] - r["z0"] + 2 * WALL) * SCALE, 1)}" fill="#3a352c"/>')
for r in rooms:
    fill = "#e6e0d0" if corridor(r["name"]) else ("#d9e6ef" if r["name"] == "Atrium" else "#f3ead3")
    out.append(f'<rect x="{X(r["x0"])}" y="{Z(r["z0"])}" width="{round((r["x1"] - r["x0"]) * SCALE, 1)}" height="{round((r["z1"] - r["z0"]) * SCALE, 1)}" fill="{fill}"/>')
for r in rooms:
    for side in r["open"]:
        if side in "NS":
            z = r["z0"] - WALL if side == "N" else r["z1"]
            out.append(f'<rect x="{X(r["x0"])}" y="{Z(z)}" width="{round((r["x1"] - r["x0"]) * SCALE, 1)}" height="{WALL * SCALE}" fill="#e6e0d0"/>')
        else:
            x = r["x0"] - WALL if side == "W" else r["x1"]
            out.append(f'<rect x="{X(x)}" y="{Z(r["z0"])}" width="{WALL * SCALE}" height="{round((r["z1"] - r["z0"]) * SCALE, 1)}" fill="#e6e0d0"/>')
for r in rooms:  # doorways last, over every wall and open end
    for side, at, width in r["doors"]:
        if side in "NS":
            z = r["z0"] - WALL if side == "N" else r["z1"]
            out.append(f'<rect x="{X(at - width / 2)}" y="{Z(z) - 0.5}" width="{round(width * SCALE, 1)}" height="{WALL * SCALE + 1}" fill="#c9432f"/>')
        else:
            x = r["x0"] - WALL if side == "W" else r["x1"]
            out.append(f'<rect x="{X(x) - 0.5}" y="{Z(at - width / 2)}" width="{WALL * SCALE + 1}" height="{round(width * SCALE, 1)}" fill="#c9432f"/>')
# the drum and its upper ring (a balcony: no ramps)
out.append(f'<circle cx="{X(dx)}" cy="{Z(dz)}" r="{round(ring * SCALE, 1)}" fill="none" stroke="#8c8574" stroke-width="1.5" stroke-dasharray="4 3"/>')
out.append(f'<circle cx="{X(dx)}" cy="{Z(dz)}" r="{round((dr + WALL / 2) * SCALE, 1)}" fill="#ece3cc" stroke="#3a352c" stroke-width="{WALL * SCALE}"/>')
for zd in (dz - dr - WALL / 2, dz + dr + WALL / 2):
    out.append(f'<rect x="{X(dx - WIDE / 2)}" y="{Z(zd) - WALL * SCALE / 2 - 0.5}" width="{round(WIDE * SCALE, 1)}" height="{WALL * SCALE + 1}" fill="#c9432f"/>')
out.append(f'<text x="{X(dx)}" y="{Z(dz) + 4}" font-size="11" font-weight="bold" fill="#2b2618" text-anchor="middle">HallOfLegends</text>')
# labels
for r in rooms:
    w, h = r["x1"] - r["x0"], r["z1"] - r["z0"]
    if corridor(r["name"]) and (min(w, h) < 20 or w < len(r["name"]) * 6.5 / SCALE):
        continue
    cx, cz = X((r["x0"] + r["x1"]) / 2), Z((r["z0"] + r["z1"]) / 2)
    if r["name"] == "Atrium":
        cz = Z(r["z0"] + 10)
    out.append(f'<text x="{cx}" y="{cz}" font-size="11" font-weight="bold" fill="#2b2618" text-anchor="middle">{r["name"]}</text>')
    out.append(f'<text x="{cx}" y="{cz + 12}" font-size="8.5" fill="#7a7260" text-anchor="middle">{int(w)} x {int(h)}</text>')
# legend
lx, ly = W - LEGEND_W + 10, PAD + 10
lines = [
    ("Chapter 1: the museum plan", 13, True),
    ("Drawn from MuseumPlan.lua (tools/plan_svg.py)", 9.5, False),
    ("", 6, False),
    ("On a 2-stud grid", 12, True),
    ("Every room box, wall face and doorway edge", 10, False),
    ("is a multiple of 2 studs. Walls are 2 thick", 10, False),
    ("and stand outside each box; neighbours", 10, False),
    ("share one wall, so no gaps and no doubles.", 10, False),
    ("Thin grid lines every 10 studs.", 10, False),
    ("", 6, False),
    ("Key", 12, True),
    ("Cream: rooms, grey: corridors, blue: the court", 10, False),
    ("Dark: walls, red: doorways", 10, False),
    ("Dashed: the drum's upper ring (y 24), a", 10, False),
    ("balcony with no ramps up to it", 10, False),
    ("", 6, False),
    ("Contents", 12, True),
    ("Each room's things are its own module,", 10, False),
    ("Level/Rooms/&lt;Room&gt;.lua, in the room's own", 10, False),
    ("studs: resize or move a room here and its", 10, False),
    ("contents follow.", 10, False),
    ("", 6, False),
    (f"{len(rooms)} spaces, {sum(len(r['doors']) for r in rooms)} doorways declared", 10, False),
]
for text, size, bold in lines:
    ly += size + 6
    if text:
        weight = ' font-weight="bold"' if bold else ""
        out.append(f'<text x="{lx}" y="{ly}" font-size="{size}"{weight} fill="#2b2618">{text}</text>')
out.append("</svg>")
open(OUT, "w").write("\n".join(out) + "\n")
print(f"{OUT}: {len(rooms)} rooms, {W} x {H}")
