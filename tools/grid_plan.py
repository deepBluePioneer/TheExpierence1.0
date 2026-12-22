"""Draws the grid level (src/ReplicatedStorage/Shared/GridLevel/GridLayout.lua) on its 4-stud grid.

A Python twin of GridMap.lua's rules (tile map, shared walls, centred doors,
posts) so the plan can be checked and drawn without Studio:

    python3 tools/grid_plan.py            # writes docs/GridPlan.svg
    qlmanage -t -s 2400 -o docs docs/GridPlan.svg && mv docs/GridPlan.svg.png docs/GridPlan.png

Prints the same problems and off-centre warnings GridMap reports.
"""
import math, re, json, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TILE = 4
OUT = sys.argv[1] if len(sys.argv) > 1 else ROOT + "/docs/GridPlan.svg"

# The layout, read from the Lua module the game builds from (or another copy of it: the level viewer's draft).
LUA = open(sys.argv[2] if len(sys.argv) > 2 else ROOT + "/src/ReplicatedStorage/Shared/GridLevel/GridLayout.lua").read()
ROOMS = []
for kind, name, x0, x1, z0, z1, h in re.findall(r'\b(room|corridor)\("(\w+)", (-?\d+), (-?\d+), (-?\d+), (-?\d+)(?:, (\d+))?', LUA):
    ROOMS.append((name, int(x0), int(x1), int(z0), int(z1), int(h or 24), "Room" if kind == "room" else "Corridor"))
CIRCLES = []
for name, body in re.findall(r'name = "(\w+)",(.*?)\n\t\}', LUA, re.S):
    m = re.search(r"circle = \{ cx = (-?\d+), cz = (-?\d+), radius = (\d+) \}", body)
    if m:
        h = int(re.search(r"height = (\d+)", body).group(1))
        inside = re.search(r'inside = "(\w+)"', body).group(1)
        CIRCLES.append((name, (int(m.group(1)), int(m.group(2))), int(m.group(3)), h, inside))
# Shaped rooms (the level viewer's generated drafts): boxes of tiles taken out of a room.
CUTS = {}
for name, *box in re.findall(r'\bcut\("(\w+)", (-?\d+), (-?\d+), (-?\d+), (-?\d+)\)', LUA):
    CUTS.setdefault(name, []).append(tuple(map(int, box)))
LINKS = []
for args in re.findall(r'\blink\(([^)]*)\)', LUA[LUA.index("Layout.Links"):]):
    parts = [p.strip() for p in args.split(",")]
    LINKS.append(tuple(p.strip('"') if p.startswith('"') else int(p) for p in parts))
DOOR_W, DOOR_H, FULL_MAX = 3, 16, 4
BOX = {r[0]: r for r in ROOMS}

problems = []
tiles = {}  # (i, j) -> room
info = {r[0]: dict(name=r[0], h=r[5], kind=r[6], inside=None) for r in ROOMS}
for name, x0, x1, z0, z1, h, kind in ROOMS:
    for i in range(x0, x1):
        for j in range(z0, z1):
            if any(a <= i < b and c <= j < d for a, b, c, d in CUTS.get(name, ())): continue
            if (i, j) in tiles:
                problems.append(f"overlap {name} / {tiles[i, j]} at tile {i},{j}")
            tiles[i, j] = name
for name, (cx, cz), rad, h, inside in CIRCLES:
    info[name] = dict(name=name, h=h, kind="Room", inside=inside)
    for i in range(cx - rad, cx + rad):
        for j in range(cz - rad, cz + rad):
            if (i + 0.5 - cx) ** 2 + (j + 0.5 - cz) ** 2 <= rad * rad:
                if tiles.get((i, j)) != inside:
                    problems.append(f"{name} tile {i},{j} not inside {inside}")
                tiles[i, j] = name

# Edges: ('x', i, j) = edge along X at z-line j from x=i to i+1 (between tiles (i,j-1) and (i,j));
#        ('z', i, j) = edge along Z at x-line i from z=j to j+1 (between tiles (i-1,j) and (i,j)).
def sides(e):
    a, i, j = e
    return ((i, j - 1), (i, j)) if a == "x" else ((i - 1, j), (i, j))

edges = {}
for (i, j), r in tiles.items():
    for e in (("x", i, j), ("x", i, j + 1), ("z", i, j), ("z", i + 1, j)):
        p, q = sides(e)
        if tiles.get(p) != tiles.get(q):
            edges[e] = (tiles.get(p), tiles.get(q))

doors = {}  # edge -> (a, b, height)
openings = []  # (a, b, axis, line, s0, s1)
def wall_of(name, axis, line):
    """A box space's full side on this grid line: (start, end) along it, or None."""
    r = BOX.get(name)
    if not r: return None
    if any(line in (cut[2:] if axis == "x" else cut[:2]) for cut in CUTS.get(name, ())): return None  # not a full side
    _, x0, x1, z0, z1 = r[:5]
    if axis == "x" and line in (z0, z1): return (x0, x1)
    if axis == "z" and line in (x0, x1): return (z0, z1)
    return None
for link in LINKS:
    a, b = link[0], link[1]
    width = link[2] if len(link) > 2 else None
    height = link[3] if len(link) > 3 else DOOR_H
    side = link[4] if len(link) > 4 else None
    shared = [e for e, (p, q) in edges.items() if {p, q} == {a, b}]
    if side:
        def ok(e):
            p, q = sides(e)
            return e[0] == "x" and ((tiles.get(q) == b) if side == "N" else (tiles.get(p) == b))
        shared = [e for e in shared if ok(e)]
        if shared:
            pick = (min if side == "N" else max)(e[2] for e in shared)
            shared = [e for e in shared if e[2] == pick]
    if not shared:
        problems.append(f"link {a}-{b}: no shared wall"); continue
    lines = {(e[0], e[2] if e[0] == "x" else e[1]) for e in shared}
    if len(lines) > 1:
        problems.append(f"link {a}-{b}: shared wall on {len(lines)} lines, give side"); continue
    axis, line = next(iter(lines))
    along = lambda e: e[1] if e[0] == "x" else e[2]
    run = sorted(along(e) for e in shared)
    r0, r1 = run[0], run[-1] + 1
    # A corridor's whole end meeting the other space: open it all.
    ends = [n for n in (a, b) if info[n]["kind"] == "Corridor" and wall_of(n, axis, line) == (r0, r1)]
    if ends and r1 - r0 <= FULL_MAX and width is None:
        s0, s1 = r0, r1
    else:
        # Centre on the shorter facing room wall (a round room: its centre).
        walls = [w for w in (wall_of(n, axis, line) for n in (a, b) if info[n]["kind"] == "Room") if w]
        if side:
            c = [ci for ci in CIRCLES if ci[0] == b][0]
            centre2 = 2 * (c[1][0] if axis == "x" else c[1][1])
        elif walls:
            w = min(walls, key=lambda w: w[1] - w[0])
            centre2 = w[0] + w[1]
        else:
            centre2 = r0 + r1
        n = width or DOOR_W
        if (centre2 - n) % 2: n += 1  # an even-length wall centres an even width
        s0 = (centre2 - n) // 2; s1 = s0 + n
        if s0 < r0 or s1 > r1:
            problems.append(f"link {a}-{b}: centred door {s0}..{s1} doesn't fit the shared wall {r0}..{r1}")
    for e in shared:
        if s0 <= along(e) < s1:
            doors[e] = (a, b, height)
    openings.append((a, b, axis, line, s0, s1))
# Off-centre check: a room wall with exactly one door should have it in the middle.
warnings = []
count = {}
for a, b, axis, line, s0, s1 in openings:
    for n in (a, b):
        w = wall_of(n, axis, line)
        if w and info[n]["kind"] == "Room": count[(n, axis, line)] = count.get((n, axis, line), 0) + 1
for a, b, axis, line, s0, s1 in openings:
    for n in (a, b):
        w = wall_of(n, axis, line)
        if w and info[n]["kind"] == "Room" and count[(n, axis, line)] == 1 and (s0 + s1) != (w[0] + w[1]):
            warnings.append(f"{n}: door to {b if n == a else a} is {abs((s0 + s1) - (w[0] + w[1])) * TILE / 2:g} studs off the middle of its wall")
print("off-centre:", len(warnings))
for w in warnings: print("  ", w)

# Rooms with no link at all, and reachability.
adj = {n: set() for n in info}
for e, (a, b, h) in doors.items():
    adj[a].add(b); adj[b].add(a)
seen, stack = {"Lobby"}, ["Lobby"]
while stack:
    for o in adj[stack.pop()]:
        if o not in seen:
            seen.add(o); stack.append(o)
for n in info:
    if n not in seen:
        problems.append(f"{n} can't be reached from the Lobby")

# Posts: every grid point a wall or lintel reaches.
vert = {}
for e in edges:
    a, i, j = e
    ends = ((i, j), (i + 1, j)) if a == "x" else ((i, j), (i, j + 1))
    for v in ends:
        vert.setdefault(v, []).append(a)
posts = list(vert)  # a post on every grid point a wall reaches (walls are panels between them)

walls = [e for e in edges if e not in doors]
print(f"{len(tiles)} floor tiles, {len(walls)} wall edges, {len(doors)} door edges, {len(posts)} posts, {len(info)} spaces")
print("problems:", len(problems))
for p in problems:
    print("  ", p)

# ---------------------------------------------------------------- SVG
xs = [i for i, _ in tiles]; zs = [j for _, j in tiles]
X0, X1, Z0, Z1 = min(xs) - 3, max(xs) + 4, min(zs) - 3, max(zs) + 4
S = 11  # px per tile
M = 70
W = (X1 - X0) * S + 2 * M
H = (Z1 - Z0) * S + 2 * M + 90
def px(i): return M + (i - X0) * S
def pz(j): return M + 60 + (j - Z0) * S

COL = {"Room": "#e9dcc4", "Corridor": "#d9d6cf"}
special = {"Atrium": "#d4e5ee", "HallOfLegends": "#eadbc0", "Greenhouse": "#d6ead2", "Elevator": "#d9d0ea",
           "EastAsianGallery": "#f0d6d0", "FlightHall": "#d7dded", "HallOfFossils": "#e2e8d4", "ArmsArmour": "#dcdee4",
           "Warehouse": "#e1dfcf", "Offices": "#e3e1dc"}
out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Helvetica, Arial, sans-serif">',
       f'<rect width="{W}" height="{H}" fill="#f7f4ee"/>',
       f'<text x="{M}" y="42" font-size="26" font-weight="700" fill="#2b2a28">Chapter 1 on the 4-stud grid</text>',
       f'<text x="{M}" y="66" font-size="14" fill="#55524c">Each small square is one 4 x 4 stud tile (one floor part, one ceiling part). Walls sit on tile edges; heavy grid lines every 10 tiles (40 studs). North is up. Doorways are centred on their room\'s wall. Dashed: the current plan\'s rooms.</text>']
# tiles
for (i, j), r in tiles.items():
    c = special.get(r, COL[info[r]["kind"]])
    out.append(f'<rect x="{px(i)}" y="{pz(j)}" width="{S}" height="{S}" fill="{c}"/>')
# grid
for i in range(X0, X1 + 1):
    heavy = i % 10 == 0
    out.append(f'<line x1="{px(i)}" y1="{pz(Z0)}" x2="{px(i)}" y2="{pz(Z1)}" stroke="{"#9b968c" if heavy else "#d2cdc3"}" stroke-width="{1.2 if heavy else 0.5}"/>')
    if heavy:
        out.append(f'<text x="{px(i)}" y="{pz(Z0) - 6}" font-size="10" fill="#7a766e" text-anchor="middle">x {i * TILE}</text>')
for j in range(Z0, Z1 + 1):
    heavy = j % 10 == 0
    out.append(f'<line x1="{px(X0)}" y1="{pz(j)}" x2="{px(X1)}" y2="{pz(j)}" stroke="{"#9b968c" if heavy else "#d2cdc3"}" stroke-width="{1.2 if heavy else 0.5}"/>')
    if heavy:
        out.append(f'<text x="{px(X0) - 6}" y="{pz(j) + 3}" font-size="10" fill="#7a766e" text-anchor="end">z {j * TILE}</text>')
# old plan outlines (world studs -> tile units)
src = open(ROOT + "/src/ServerStorage/Level/MuseumPlan.lua").read()
for m in re.finditer(r"x0 = (-?\d+), x1 = (-?\d+), z0 = (-?\d+), z1 = (-?\d+)", src[src.index("Plan.ROOMS = {"):src.index("} :: { Room }")]):
    a, b, c, d = (int(v) / TILE for v in m.groups())
    out.append(f'<rect x="{px(a):.1f}" y="{pz(c):.1f}" width="{(b - a) * S:.1f}" height="{(d - c) * S:.1f}" fill="none" stroke="#b5452f" stroke-width="1" stroke-dasharray="4 3" opacity="0.7"/>')
# walls and doors
def seg(e):
    a, i, j = e
    return (px(i), pz(j), px(i + 1), pz(j)) if a == "x" else (px(i), pz(j), px(i), pz(j + 1))
for e in walls:
    x1, y1, x2, y2 = seg(e)
    out.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#2f2d2a" stroke-width="3" stroke-linecap="square"/>')
for e in doors:
    x1, y1, x2, y2 = seg(e)
    out.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#2e8b57" stroke-width="3" stroke-dasharray="2 2"/>')
for (i, j) in posts:
    out.append(f'<rect x="{px(i) - 2}" y="{pz(j) - 2}" width="4" height="4" fill="#2f2d2a"/>')
# labels
LABEL = {"Atrium": "Great Court", "Lobby": "Front Hall", "FrontHallWestCorridor": "West hall", "FrontHallEastCorridor": "East hall",
         "EastAsianGallery": "Asia Gallery", "FlightHall": "Flight &amp; Space", "HallOfFossils": "Hall of Fossils", "ArmsArmour": "Arms &amp; Armour",
         "GreatHall": "Parthenon Gallery", "EgyptianHall": "Egyptian Hall", "AssyrianRooms": "Assyrian", "GreekRooms": "Greek",
         "Greenhouse": "Glasshouse", "HallOfLegends": "Hall of Legends", "AsiaWestCorridor": "West corridor", "AsiaEastCorridor": "East corridor",
         "StaffCorridor": "Staff", "NorthWestCorridor": "NW corridor", "Warehouse": "Warehouse", "Offices": "Offices", "Elevator": "Lift",
         "LoadingCorridor": "Loading", "NorthWestCorridorEast": "NW corridor"}
for name in info:
    ts = [(i, j) for (i, j), r in tiles.items() if r == name]
    if name not in LABEL or not ts:
        continue
    i0 = min(i for i, _ in ts); i1 = max(i for i, _ in ts) + 1
    j0 = min(j for _, j in ts); j1 = max(j for _, j in ts) + 1
    cx, cy = (px(i0) + px(i1)) / 2, (pz(j0) + pz(j1)) / 2
    if name == "Atrium":
        cy = pz(j0) + 28
    vertical = name in ("StaffCorridor", "NorthWestCorridor")
    size = f"{(i1 - i0) * TILE} x {(j1 - j0) * TILE} st, h {info[name]['h']}"
    if info[name]["kind"] == "Corridor" and name not in ("FrontHallWestCorridor", "FrontHallEastCorridor"):
        rot = f' transform="rotate(-90 {cx} {cy})"' if vertical else ""
        out.append(f'<text x="{cx}" y="{cy + 4}" font-size="11" fill="#4a4741" text-anchor="middle"{rot}>{LABEL[name]}</text>')
    else:
        out.append(f'<text x="{cx}" y="{cy}" font-size="15" font-weight="700" fill="#2b2a28" text-anchor="middle">{LABEL[name]}</text>')
        out.append(f'<text x="{cx}" y="{cy + 15}" font-size="11" fill="#5b5850" text-anchor="middle">{(i1 - i0)} x {(j1 - j0)} tiles · {size}</text>')
# legend
ly = H - 40
items = [("#2f2d2a", "Wall (one panel per tile edge, 1 stud thick, on the grid line)", "line"),
         ("#2e8b57", "Doorway (tile edges left open; 16 high)", "dash"),
         ("#2f2d2a", "Post (every grid point on a wall; walls are 3-stud panels between them)", "post"),
         ("#b5452f", "Current plan's room boxes", "old")]
x = M
for color, text, kind in items:
    if kind == "line":
        out.append(f'<line x1="{x}" y1="{ly}" x2="{x + 26}" y2="{ly}" stroke="{color}" stroke-width="3"/>')
    elif kind == "dash":
        out.append(f'<line x1="{x}" y1="{ly}" x2="{x + 26}" y2="{ly}" stroke="{color}" stroke-width="3" stroke-dasharray="2 2"/>')
    elif kind == "post":
        out.append(f'<rect x="{x + 10}" y="{ly - 3}" width="6" height="6" fill="{color}"/>')
    else:
        out.append(f'<rect x="{x}" y="{ly - 7}" width="26" height="14" fill="none" stroke="{color}" stroke-dasharray="4 3"/>')
    out.append(f'<text x="{x + 34}" y="{ly + 4}" font-size="12" fill="#3a3833">{text}</text>')
    x += 34 + len(text) * 6.4 + 30
stats = f"{len(tiles)} tiles · {len(walls)} wall pieces · {len(doors)} doorway edges · {len(posts)} posts · {len(info)} spaces · {len(problems)} layout problems · {len(warnings)} doors off-centre"
out.append(f'<text x="{M}" y="{H - 14}" font-size="12" fill="#55524c">{stats}</text>')
out.append("</svg>")
open(OUT, "w").write("\n".join(out))
json.dump({"tiles": len(tiles), "walls": len(walls), "doors": len(doors), "posts": len(posts)}, sys.stdout)
