"""One-off converter: the old-layout gallery tables in LevelBuilder.lua -> room
modules (src/ServerStorage/Level/Rooms/<Room>.lua) in each room's own studs.

Each old point goes through its gallery's move (MuseumPlan MOVES: old box ->
new centre and turn), then is measured from the nearest wall of the new grid
room: within a third of the room from a wall it keeps its exact distance from
that wall (a case 5 studs off the wall stays 5 off it, though the room's size
snapped by up to a stud); in the middle third it keeps its place from the
centre. Room-local: x from the room's west wall face (x0), z from its north
wall face (z0).

Run from the repo root: python3 tools/level-migration/to_rooms.py
It prints the tables; the room modules were written from its output. It reads
Plan.MOVES and the old tables from git history (commit ddb0e64): they are gone
from the current MuseumPlan / LevelBuilder.
"""

import math
import re
import sys

ROOT = "src/ServerStorage/Level/"
plan = open(ROOT + "MuseumPlan.lua").read()
builder = open(ROOT + "LevelBuilder.lua").read()

MOVES = {}
for m in re.finditer(
    r"(\w+) = \{ x0 = (-?[\d.]+), x1 = (-?[\d.]+), z0 = (-?[\d.]+), z1 = (-?[\d.]+), at = Vector3\.new\((-?[\d.]+), (-?[\d.]+), (-?[\d.]+)\), turn = (-?\d+)(?:, pivot = Vector3\.new\((-?[\d.]+), (-?[\d.]+), (-?[\d.]+)\))?",
    plan,
):
    g = m.groups()
    x0, x1, z0, z1 = map(float, g[1:5])
    at = (float(g[5]), float(g[7]))
    pivot = (float(g[9]), float(g[11])) if g[9] else ((x0 + x1) / 2, (z0 + z1) / 2)
    MOVES[g[0]] = dict(box=(x0, x1, z0, z1), at=at, turn=int(g[8]), pivot=pivot)

ROOMS = {}
for m in re.finditer(r'name = "(\w+)",\s*(?:style = "\w+",[^\n]*\n\s*)?x0 = (-?[\d.]+), x1 = (-?[\d.]+), z0 = (-?[\d.]+), z1 = (-?[\d.]+)', plan):
    ROOMS[m.group(1)] = tuple(map(float, m.groups()[1:]))


DOORS = {}
for m in re.finditer(r'name = "(\w+)",(.*?)\n\t\},?\n', plan[plan.index("Plan.ROOMS"):], re.S):
    DOORS[m.group(1)] = [(d.group(1), float(d.group(2))) for d in re.finditer(r'side = "([NSEW])", at = (-?[\d.]+)', m.group(2))]


def rot(turn, x, z):
    t = math.radians(turn)
    c, s = round(math.cos(t), 12), round(math.sin(t), 12)
    return c * x + s * z, -s * x + c * z


class Mapper:
    def __init__(self, name):
        mv = MOVES[name]
        self.mv = mv
        self.room = ROOMS[name]
        self.doors = DOORS.get(name, [])
        x0, x1, z0, z1 = mv["box"]
        corners = [self.raw(x, z) for x, z in ((x0, z0), (x1, z0), (x0, z1), (x1, z1))]
        self.old = (min(c[0] for c in corners), max(c[0] for c in corners), min(c[1] for c in corners), max(c[1] for c in corners))

    def raw(self, x, z):
        px, pz = self.mv["pivot"]
        rx, rz = rot(self.mv["turn"], x - px, z - pz)
        return rx + self.mv["at"][0], rz + self.mv["at"][1]

    WALL_BAND = 12  # within this of a wall: keeps its distance from that wall

    @staticmethod
    def axis(v, o0, o1, n0, n1):
        if v - o0 <= Mapper.WALL_BAND:
            return n0 + (v - o0)
        if o1 - v <= Mapper.WALL_BAND:
            return n1 - (o1 - v)
        return (n0 + n1) / 2 + (v - (o0 + o1) / 2)

    def point(self, x, z):
        """old world (x, z) -> room-local (x, z), on a door's centre line when within half a stud of it"""
        wx, wz = self.raw(x, z)
        o, r = self.old, self.room
        nx = self.axis(wx, o[0], o[1], r[0], r[1]) - r[0]
        nz = self.axis(wz, o[2], o[3], r[2], r[3]) - r[2]
        for side, at in self.doors:
            if side in "NS" and abs(nx - (at - r[0])) <= 1.05:
                nx = at - r[0]
            elif side in "EW" and abs(nz - (at - r[2])) <= 1.05:
                nz = at - r[2]
        return float(round(nx)), float(round(nz))

    def dir(self, dx, dz):
        return rot(self.mv["turn"], dx, dz)

    def rect(self, x0, z0, x1, z1):
        """a floor box (a runner): its centre mapped, its size kept (turned with the room)"""
        cx, cz = self.point((x0 + x1) / 2, (z0 + z1) / 2)
        w, d = self.dir(x1 - x0, z1 - z0)
        w, d = abs(w), abs(d)
        x0, x1 = max(0, cx - w / 2), min(self.room[1] - self.room[0], cx + w / 2)
        z0, z1 = max(0, cz - d / 2), min(self.room[3] - self.room[2], cz + d / 2)
        return x0, z0, x1, z1


def num(v):
    v = round(v, 2)
    return str(int(v)) if float(v).is_integer() else repr(v)


AXES = {"Vector3.zAxis": (0, 1), "-Vector3.zAxis": (0, -1), "Vector3.xAxis": (1, 0), "-Vector3.xAxis": (-1, 0)}
NAMES = {(0, 1): "S", (0, -1): "N", (1, 0): "E", (-1, 0): "W"}


def facing(mp, text):
    text = text.strip()
    if text in AXES:
        d = mp.dir(*AXES[text])
        return NAMES[(round(d[0]), round(d[1]))]
    m = re.match(r"toward\((-?[\d.]+), (-?[\d.]+), (-?[\d.]+), (-?[\d.]+)\)", text)
    if m:
        a = mp.point(float(m.group(1)), float(m.group(2)))
        b = mp.point(float(m.group(3)), float(m.group(4)))
        return f"toward({num(a[0])}, {num(a[1])}, {num(b[0])}, {num(b[1])})"
    raise ValueError(text)


def exhibits(table, room):
    mp = Mapper(room)
    start = builder.index(f"local {table}")
    body = builder[start : builder.index("\n}\n", start)]
    out = []
    for line in body.split("\n"):
        m = re.match(r"\s*\{ (.*) \},?(.*)$", line)
        if not m or "kind =" not in line:
            if line.strip().startswith("--"):
                out.append("\t\t" + line.strip())
            continue
        fields = m.group(1)
        x = float(re.search(r"x = (-?[\d.]+)", fields).group(1))
        z = float(re.search(r"z = (-?[\d.]+)", fields).group(1))
        f = re.search(r"facing = (.*?)(?:, \w+ =|$)", fields).group(1)
        lx, lz = mp.point(x, z)
        fields = re.sub(r"x = -?[\d.]+", f"x = {num(lx)}", fields, count=1)
        fields = re.sub(r"z = -?[\d.]+", f"z = {num(lz)}", fields, count=1)
        fields = fields.replace(f"facing = {f}", f"facing = {facing(mp, f)}")
        out.append("\t\t{ " + fields + " },")
    return "\n".join(out)


if __name__ == "__main__":
    for table, room in [
        ("FOSSIL_EXHIBITS", "HallOfFossils"),
        ("ARMOUR_EXHIBITS", "ArmsArmour"),
        ("EAST_EXHIBITS", "EastAsianGallery"),
        ("EGYPT_EXHIBITS", "EgyptianHall"),
        ("SPACE_EXHIBITS", "FlightHall"),
    ]:
        print(f"-- {room} ({table})")
        print(exhibits(table, room))


def hangings():
    mp = Mapper("FlightHall")
    start = builder.index("local SPACE_HANGING")
    body = builder[start : builder.index("\n}\n", start)]
    out = []
    for m in re.finditer(r'\{ prop = "(\w+)", x = (-?[\d.]+), z = (-?[\d.]+), y = ([\d.]+), h = ([\d.]+), max = ([\d.]+), facing = (.*?), plaque = \{ (-?[\d.]+), (-?[\d.]+), (-?[\d.]+), (-?[\d.]+) \}, kicker = "([^"]+)" \}', body):
        g = m.groups()
        lx, lz = mp.point(float(g[1]), float(g[2]))
        px, pz = mp.point(float(g[7]), float(g[8]))
        fx, fz = mp.dir(float(g[9]), float(g[10]))
        out.append(f'\t\t{{ prop = "{g[0]}", x = {num(lx)}, z = {num(lz)}, y = {g[3]}, h = {g[4]}, max = {g[5]}, facing = {facing(mp, g[6])}, plaque = {{ {num(px)}, {num(pz)}, {num(round(fx))}, {num(round(fz))} }}, kicker = "{g[11]}" }},')
    return "\n".join(out)


def beds():
    mp = Mapper("Greenhouse")
    start = builder.index("GH.BEDS = {")
    body = builder[start : builder.index("\n}\n", start)]
    out = []
    for m in re.finditer(r"x0 = (-?[\d.]+), x1 = (-?[\d.]+), z0 = (-?[\d.]+), z1 = (-?[\d.]+),\s*feature = \{ (.*?) \},\s*fill = (\{.*?\}),\s*count = (\d+)", body, re.S):
        x0, z0, x1, z1 = mp.rect(float(m.group(1)), float(m.group(3)), float(m.group(2)), float(m.group(4)))
        feats = []
        for f in re.finditer(r'\{ "(\w+)", (-?[\d.]+), (-?[\d.]+) \}', m.group(5)):
            a = mp.point(float(f.group(2)), float(f.group(3)))
            feats.append(f'{{ "{f.group(1)}", {num(a[0])}, {num(a[1])} }}')
        out.append(f"\t\t{{\n\t\t\tx0 = {num(x0)}, x1 = {num(x1)}, z0 = {num(z0)}, z1 = {num(z1)},\n\t\t\tfeature = {{ {', '.join(feats)} }},\n\t\t\tfill = {m.group(6)},\n\t\t\tcount = {m.group(7)},\n\t\t}},")
    return "\n".join(out)


def dressing():
    mp = Mapper("Greenhouse")
    start = builder.index("GH.DRESSING = {")
    body = builder[start : builder.index("\n}\n", start)]
    out = []
    for m in re.finditer(r'\{ "(\w+)", (-?[\d.]+), (-?[\d.]+), (-?Vector3\.\wAxis) \}', body):
        a = mp.point(float(m.group(2)), float(m.group(3)))
        out.append(f'{{ "{m.group(1)}", {num(a[0])}, {num(a[1])}, {facing(mp, m.group(4))} }}')
    return ", ".join(out)


def pts(room, pairs):
    mp = Mapper(room)
    return [tuple(num(v) for v in mp.point(x, z)) for x, z in pairs]


def rects(room, boxes):
    mp = Mapper(room)
    return [tuple(num(v) for v in mp.rect(*b)) for b in boxes]


if __name__ == "__main__" and len(sys.argv) > 1 and sys.argv[1] == "extra":
    print("-- hangings\n" + hangings())
    print("-- beds\n" + beds())
    print("-- dressing\n" + dressing())
    print("moonlight", pts("Greenhouse", [(-80, 242), (-27, 242), (26, 242)]))
    print("fossil runner", rects("HallOfFossils", [(-60, -250, 60, -184)]))
    print("armour runner", rects("ArmsArmour", [(-154, -200, -146, -165)]))
    print("banners (old x+1.6, z -249.9)", pts("ArmsArmour", [(bx + 1.6, -249.9) for bx in (-187.5, -162.5, -137.5, -112.5, -90)]), "poles z -249.8", pts("ArmsArmour", [(-187.5 + 1.6, -249.8)]))
    print("east runner", rects("EastAsianGallery", [(146, -231, 154, -165)]))
    print("egypt runner", rects("EgyptianHall", [(-176, 146, -75, 154)]))
    print("space floor", rects("FlightHall", [(140, 62, 200, 121.5)]))
    print("flagstones", rects("Greenhouse", [(-110, 200, 50, 280)]))
    for n in ("HallOfFossils", "ArmsArmour", "EastAsianGallery", "EgyptianHall", "FlightHall", "Greenhouse"):
        r = ROOMS[n]
        print(n, "size", num(r[1] - r[0]), "x", num(r[3] - r[2]), "turn", MOVES[n]["turn"])
