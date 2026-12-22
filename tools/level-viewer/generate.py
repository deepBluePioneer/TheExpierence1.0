"""Generates a museum on the tile grid from a seed: the same seed always gives the same level.

1. The Front Hall (Lobby) with the lift on its south, then the Great Court (Atrium)
   north of it, beside it, or beyond a first gallery: the seed picks which.
2. A mix of the other rooms (ZONES), each in a random size and shape, is put at
   the end of a short corridor off a wall of a room already placed. Of many tries
   the most compact wins, with front and staff rooms drawn to their own zones.
3. Extra corridors join rooms far apart by foot, first the
   ones with a single exit, so a chase has loops and no dead ends.
A few whole layouts are tried per seed and the best one kept: no dead ends, then
no room that is the only way into part of the museum, then the most compact.

Corridors curve where there's room: sweeping bends, S-curves and bows, some with
a round hall, alcoves or a wider stretch. One that doesn't fit is drawn square.

A shaped space is a box with cuts: boxes of tiles taken out of it. Doors are in
the middle of a stretch of wall, one per side of a room.
"""
import functools
import math
import random

CORRIDOR = 4  # tiles wide; room sizes are even so it centres on their walls
ARM = 6  # tiles: the narrowest any part of a shaped room gets
ATTEMPTS = 25
JOG = 4  # tiles: the shortest sidestep a Z corridor makes (less looks like a kink)

# Shapes (make_mask draws them). Galleries get the showpieces, working rooms simpler ones.
SHAPES = ["L", "T", "U", "H", "cross", "step", "pinwheel", "pyramid", "octagon", "hexagon", "diamond",
          "round", "oval", "quatrefoil", "apse", "keyhole", "ring", "ring"]
PLAIN = ["box", "L", "L", "T", "step", "H", "pinwheel", "octagon"]
SMALL = ["octagon", "diamond", "apse", "oval"]

# zone: name: (width range, depth range) in tiles, height in studs, shapes.
# Front rooms gather round the Lobby, staff rooms together at the back, the rest round the court.
ZONES = {
    "entrance": {
        "Lobby": ((16, 26), (14, 22), 24, ["octagon", "oval", "apse", "pyramid", "cross"]),
        "Atrium": ((38, 52), (32, 46), 44, ["octagon", "octagon", "hexagon", "oval", "round", "quatrefoil", "cross"]),
    },
    "gallery": {
        "EgyptianHall": ((18, 30), (22, 34), 32, SHAPES),
        "AssyrianRooms": ((10, 18), (12, 20), 24, SHAPES),
        "GreekRooms": ((10, 18), (12, 20), 24, SHAPES),
        "GreatHall": ((14, 20), (26, 38), 24, SHAPES),
        "EastAsianGallery": ((22, 34), (18, 26), 24, SHAPES),
        "FlightHall": ((26, 40), (16, 22), 44, SHAPES),
        "HallOfFossils": ((16, 24), (24, 36), 32, SHAPES),
        "ArmsArmour": ((20, 32), (16, 24), 24, SHAPES),
        "Greenhouse": ((26, 42), (16, 24), 32, SHAPES),
        "Theater": ((18, 26), (22, 32), 36, ["pyramid", "apse", "hexagon", "keyhole"]),
        "Planetarium": ((18, 26), (18, 26), 40, ["round"]),
        "Library": ((16, 26), (18, 28), 32, SHAPES),
        "DiscoveryRoom": ((14, 22), (14, 22), 20, SHAPES),
        "SculptureGarden": ((22, 34), (18, 28), 32, SHAPES),
    },
    "front": {
        "Cafeteria": ((18, 28), (14, 22), 24, PLAIN),
        "Kitchen": ((10, 14), (10, 16), 16, PLAIN),
        "GiftShop": ((12, 18), (12, 18), 20, PLAIN),
        "CoatCheck": ((8, 12), (8, 12), 16, SMALL),
        "Restrooms": ((10, 14), (8, 12), 16, SMALL),
    },
    "staff": {
        "Warehouse": ((20, 30), (20, 28), 48, PLAIN),
        "Offices": ((14, 24), (18, 26), 24, PLAIN),
        "StorageVault": ((16, 24), (18, 28), 24, PLAIN),
        "RestorationLab": ((14, 22), (14, 20), 20, PLAIN),
        "SpecimenRoom": ((12, 18), (12, 20), 20, PLAIN),
        "SecurityRoom": ((8, 12), (8, 14), 16, SMALL),
        "BoilerRoom": ((12, 18), (12, 18), 24, PLAIN),
        "LoadingDock": ((18, 26), (12, 18), 32, PLAIN),
        "Archives": ((10, 16), (16, 24), 20, PLAIN),
    },
}
ROOMS = {name: spec for zone in ZONES.values() for name, spec in zone.items()}
ZONE = {name: zone for zone, names in ZONES.items() for name in names}
MIN_ROOMS, MAX_ROOMS, DEFAULT_ROOMS = 8, len(ROOMS), 15  # counting the Lobby and the Atrium


def pick_rooms(rng, count):
    """The rooms of this level besides the Lobby and the Atrium, in the order they are placed."""
    left = count - 2
    share = left / (MAX_ROOMS - 2)
    front, staff = (rng.sample(list(ZONES[z]), round(share * len(ZONES[z]))) for z in ("front", "staff"))
    galleries = rng.sample(list(ZONES["gallery"]), left - len(front) - len(staff))
    if "Kitchen" in front:  # it comes with a cafeteria, placed after it
        front.remove("Kitchen")
        front.append("Kitchen" if "Cafeteria" in front else "Cafeteria")
    return front + galleries + staff


def even(rng, low, high):
    return rng.randrange(low, high + 1, 2)


def make_mask(rng, shape, w, d):
    """The tiles of a w x d room of this shape, as rows of booleans; None if it's too small for it.

    Everything is drawn from the middle: x and z are tile centres, a and b half
    the width and depth. Every shape keeps at least 4 tiles of straight wall on
    each side for a corridor to meet.
    """
    a, b = w / 2, d / 2

    def sloped(top, side):
        """Half the width at depth z: from `top` at the far ends out to the full width `side` from the middle."""
        return lambda x, z: abs(x) <= top + (a - top) * min(1, (b - 0.5 - abs(z)) / (b - 0.5 - side))

    if shape == "box":
        solid = lambda x, z: True
    elif shape in ("L", "step", "pinwheel"):
        spare_w, spare_d = (w - ARM, d - ARM) if shape == "L" else ((w - ARM) // 2, (d - ARM) // 2)
        if min(spare_w, spare_d) < 4:
            return None
        cw, cd = even(rng, 4, min(spare_w, w // 2 + 2)), even(rng, 4, min(spare_d, d // 2 + 2))
        if shape == "pinwheel":  # each corner's notch is turned a quarter from the last
            long, short = even(rng, 4, min(spare_w, spare_d)), 2
            notches = [(-1, -1, long, short), (1, -1, short, long), (1, 1, long, short), (-1, 1, short, long)]
        else:
            notches = [(-1, -1, cw, cd)] + ([(1, 1, cw, cd)] if shape == "step" else [])
        solid = lambda x, z: not any(x * sx > a - nw and z * sz > b - nd for sx, sz, nw, nd in notches)
    elif shape in ("T", "cross"):
        spare_w, spare_d = (w - ARM) // 2, d - ARM if shape == "T" else (d - ARM) // 2
        if min(spare_w, spare_d) < 2:
            return None
        cw, cd = even(rng, 2, spare_w), even(rng, 2, min(spare_d, d // 2))
        solid = lambda x, z: abs(x) < a - cw or (z if shape == "T" else abs(z)) < b - cd
    elif shape in ("U", "H"):
        deepest = d - ARM if shape == "U" else (d - ARM) // 2
        if w < 2 * ARM + 4 or deepest < 4:
            return None
        gap, deep = even(rng, 4, w - 2 * ARM) / 2, even(rng, 4, deepest)
        solid = lambda x, z: abs(x) > gap or (z if shape == "U" else abs(z)) < b - deep
    elif shape == "pyramid":  # two or three steps in towards one end
        steps = rng.choice([2, 3])
        tread, rise = (w - ARM) // 2 // steps // 2 * 2, d // (steps + 1)
        if tread < 2 or rise < 3:
            return None
        solid = lambda x, z: abs(x) < a - tread * max(0, steps - int((b - z) // rise))
    elif shape == "octagon":
        c = rng.randint(2, max(2, min(w, d) // 3))
        if min(w, d) - 2 * c < 4:
            return None
        solid = lambda x, z: (a - abs(x)) + (b - abs(z)) >= c + 0.5
    elif shape == "hexagon":
        if min(w, d) < 12:
            return None
        solid = sloped(w // 4 + 0.1, 2.5)
    elif shape == "diamond":
        solid = sloped(2.1, 1.4)
    elif shape in ("round", "oval"):
        solid = lambda x, z: (x / a) ** 2 + (z / b) ** 2 <= 1
    elif shape == "quatrefoil":  # four round lobes about the middle
        q = w // 4 + 1
        if w != d or w < 18:
            return None
        solid = lambda x, z: (max(abs(x), abs(z)) < a - q
                              or min(abs(x), abs(z)) ** 2 + (max(abs(x), abs(z)) - (a - q)) ** 2 <= q * q)
    elif shape == "apse":  # a hall with one round end
        deep = min(a, d - 4)
        solid = lambda x, z: z < b - deep or (x / a) ** 2 + ((z - b + deep) / deep) ** 2 <= 1
    elif shape == "keyhole":  # a round room with a straight hall out of it
        if d < w + 4 or w < 14:
            return None
        nave = even(rng, 6, w // 2) / 2
        solid = lambda x, z: x * x + (z + b - a) ** 2 <= a * a or (abs(x) < nave and z > a - b)
    else:  # ring: round an open courtyard
        if min(w, d) < 2 * ARM + 4:
            return None
        ha, hb = (even(rng, 4, min(n - 2 * ARM, n // 2)) / 2 for n in (w, d))
        curved, c = rng.random() < 0.5, rng.randint(0, 3)
        solid = lambda x, z: ((a - abs(x)) + (b - abs(z)) >= c + 0.5
                              and ((x / ha) ** 2 + (z / hb) ** 2 > 1 if curved else abs(x) > ha or abs(z) > hb))
    mask = [[solid(x + 0.5 - a, z + 0.5 - b) for x in range(w)] for z in range(d)]
    return mask[::-1] if rng.random() < 0.5 else mask


def cuts_of(mask):
    """The boxes (x0, x1, z0, z1) of tiles missing from a mask."""
    cuts, open_runs = [], {}
    for z, row in enumerate(mask + [[True] * len(mask[0])]):
        runs, start = set(), None
        for x, solid in enumerate(row + [True]):
            if not solid and start is None:
                start = x
            elif solid and start is not None:
                runs.add((start, x))
                start = None
        for run in [run for run in open_runs if run not in runs]:
            cuts.append((*run, open_runs.pop(run), z))
        for run in runs:
            open_runs.setdefault(run, z)
    return sorted(cuts)


def drum_radius(mask):
    """The biggest round room that fits in the middle of the court with room to walk round it."""
    a, b = len(mask[0]) / 2, len(mask) / 2
    nearest = min((((x + 0.5 - a) ** 2 + (z + 0.5 - b) ** 2) ** 0.5
                   for z, row in enumerate(mask) for x, solid in enumerate(row) if not solid), default=min(a, b))
    return int(min(nearest - ARM, min(a, b) - 8))


def make_room(rng, name):
    wide, deep, height, shapes = ROOMS[name]
    while True:
        w, d = even(rng, *wide), even(rng, *deep)
        shape = rng.choice(shapes)
        if shape in ("round", "quatrefoil"):
            w = d = min(w, d) if name == "Atrium" else min(max(w, d), 26)
        # The Lobby stays upright (the lift is on its south); the others may be turned a quarter.
        turned = name not in ("Lobby", "Atrium") and rng.random() < 0.5
        mask = make_mask(rng, shape, w, d)
        if mask is None:
            continue
        if turned:
            mask = [list(row) for row in zip(*mask)]
            w, d = d, w
        room = {"name": name, "shape": shape, "w": w, "d": d, "cuts": cuts_of(mask),
                "height": max(16, height + rng.choice([-4, 0, 0, 4, 8]))}
        if name == "Atrium":
            room["drum"] = drum_radius(mask)
            if room["drum"] < 7:
                continue
        return room


def ports(room):
    """side -> where along that side (from the room's corner) a corridor's middle meets it."""
    found = {}
    for side in "NSWE":
        length = room["w"] if side in "NS" else room["d"]
        solid = [True] * length
        for x0, x1, z0, z1 in room["cuts"]:
            touches = {"N": z0 == 0, "S": z1 == room["d"], "W": x0 == 0, "E": x1 == room["w"]}[side]
            if touches:
                for t in range(*((x0, x1) if side in "NS" else (z0, z1))):
                    solid[t] = False
        best, start = (0, 0), None
        for t in range(length + 1):
            if t < length and solid[t]:
                start = t if start is None else start
            elif start is not None:
                best, start = max(best, (t - start, -start)), None
        run, start = best[0], -best[1]
        if run >= CORRIDOR:  # an odd stretch, only in a shaped room, puts it half a tile off the middle
            found[side] = start + run // 2
    return found


def sample(points, radius):
    """Points every quarter tile or so along a corridor's middle, its corners rounded to a radius."""
    line = []

    def straight(p, q):
        n = max(1, int(math.dist(p, q) * 4))
        line.extend((p[0] + (q[0] - p[0]) * i / n, p[1] + (q[1] - p[1]) * i / n) for i in range(n + 1))

    at, last = points[0], len(points) - 1
    for i in range(1, last):
        p, corner, q = points[i - 1], points[i], points[i + 1]
        into, out = math.dist(p, corner), math.dist(corner, q)
        # A leg between two corners is shared by both bends.
        bend = min(radius, into / (1 if i == 1 else 2), out / (1 if i == last - 1 else 2))
        u = ((corner[0] - p[0]) / into, (corner[1] - p[1]) / into)
        v = ((q[0] - corner[0]) / out, (q[1] - corner[1]) / out)
        start = (corner[0] - u[0] * bend, corner[1] - u[1] * bend)
        straight(at, start)
        n = max(1, int(bend * 8))
        for k in range(n + 1):
            t = math.pi / 2 * k / n
            line.append(tuple(start[c] + bend * (u[c] * math.sin(t) + v[c] * (1 - math.cos(t))) for c in (0, 1)))
        at = (corner[0] + v[0] * bend, corner[1] + v[1] * bend)
    straight(at, points[-1])
    return line


@functools.lru_cache(None)
def stamp(x, z, wide):
    """The tiles, from a point's own, that a corridor `wide` tiles to each side covers there (x, z: eighths of a tile)."""
    return [(u, v) for u in range(-5, 6) for v in range(-5, 6)
            if (u + 0.5 - x / 8) ** 2 + (v + 0.5 - z / 8) ** 2 <= wide * wide + 0.01
            # and always a 3 x 3 block, so nothing pinches where it runs diagonally
            or max(abs(u + 0.5 - x / 8), abs(v + 0.5 - z / 8)) <= 1.75]


def swing(start, end, upright, bow):
    """An S from start to end, or for two facing points a bow `bow` tiles deep. It leaves both ends straight."""
    along, across = (1, 0) if upright else (0, 1)
    length, jog, line = end[along] - start[along], end[across] - start[across], []
    n = int(abs(length) + abs(jog) + abs(bow)) * 6
    for i in range(n + 1):
        t = i / n
        point = [0, 0]
        point[along] = start[along] + length * t
        point[across] = start[across] + jog * (1 - math.cos(math.pi * t)) / 2 + bow * (1 - math.cos(2 * math.pi * t)) / 2
        line.append(tuple(point))
    return line


def apart(a, b, gap):
    return a[1] + gap <= b[0] or b[1] + gap <= a[0] or a[3] + gap <= b[2] or b[3] + gap <= a[2]


OPPOSITE = {"N": "S", "S": "N", "W": "E", "E": "W"}
HALF = CORRIDOR // 2


class Museum:
    def __init__(self, rng):
        self.rng = rng
        self.rooms, self.boxes, self.free = {}, {}, {}  # free: name -> {side: grid line position along it}
        self.corridors, self.links, self.next = [], [], {}  # next: room -> rooms one corridor away
        self.cuts, self.parts = {}, {}  # curved corridors: their cuts, and the boxes their tiles fill

    def put(self, room, x, z):
        name = room["name"]
        self.rooms[name] = room
        self.boxes[name] = (x, x + room["w"], z, z + room["d"])
        self.free[name] = {s: p + (x if s in "NS" else z) for s, p in ports(room).items()}
        self.next[name] = set()

    def clear(self, box, touching=(), gap=1):
        return all(name in touching or apart(box, other, gap)
                   or name in self.parts and all(apart(box, part, gap) for part in self.parts[name])
                   for name, other in self.boxes.items())

    def end(self, name, side):
        """The first row of tiles of a corridor off a room's free wall."""
        line, mid = self.edge(name, side), self.free[name][side]
        span, row = (mid - HALF, mid + HALF), (line - 1, line) if side in "NW" else (line, line + 1)
        return (*span, *row) if side in "NS" else (*row, *span)

    def curve(self, a, side_a, b, side_b, line, extra=None):
        """A corridor along a line of points as one shaped space (box, cuts, parts), or None if it doesn't fit."""
        # A cheap look along the middle first: most lines that don't fit stop here.
        for x, z in line[16:-16:8]:
            if not self.clear((x - 1, x + 1, z - 1, z + 1)):
                return None
        length = sum(math.dist(p, q) for p, q in zip(line, line[1:]))
        tiles, walked = set(), 0
        for i, (x, z) in enumerate(line):
            walked += math.dist(line[i - 1], (x, z)) if i else 0
            wide = HALF + (1 if extra == "wide" and 4 < walked < length - 4 else 0)
            tiles.update((int(x // 1) + u, int(z // 1) + v) for u, v in stamp(round(x % 1 * 8), round(z % 1 * 8), wide))
        if extra == "hall":  # a round hall halfway
            x, z = (round(c) for c in line[len(line) // 2])
            r = self.rng.choice([5, 6, 7])
            tiles |= {(tx, tz) for tx in range(x - r, x + r) for tz in range(z - r, z + r)
                      if (tx + 0.5 - x) ** 2 + (tz + 0.5 - z) ** 2 <= r * r}
        if extra == "alcoves":  # niches 4 wide, on alternate sides
            step, side = 28, 1
            for i in range(24, len(line) - 24, step):
                (x, z), (x1, z1) = line[i], line[i + 1]
                if abs(x1 - x) < 0.02 or abs(z1 - z) < 0.02:  # only off a straight stretch
                    x, z, upright = round(x), round(z), abs(x1 - x) < abs(z1 - z)
                    near, far = sorted((side * HALF, side * (HALF + 2)))
                    tiles |= {(x + u, z + v) if upright else (x + v, z + u) for u in range(near, far) for v in range(-2, 2)}
                    side = -side
        ends = [self.end(a, side_a), self.end(b, side_b)]
        for name, side in ((a, side_a), (b, side_b)):
            line_at, axis = self.edge(name, side), 1 if side in "NS" else 0
            tiles = {t for t in tiles if (t[axis] < line_at - 1 if side in "NW" else t[axis] > line_at)}
        if not tiles:
            return None

        def parts_of(tiles, solid):
            x0, x1 = min(x for x, _ in tiles), max(x for x, _ in tiles) + 1
            z0, z1 = min(z for _, z in tiles), max(z for _, z in tiles) + 1
            mask = [[((x, z) in tiles) != solid for x in range(x0, x1)] for z in range(z0, z1)]
            return (x0, x1, z0, z1), cuts_of(mask)
        (x0, _, z0, _), parts = parts_of(tiles, True)
        parts = [(x0 + p, x0 + q, z0 + u, z0 + v) for p, q, u, v in parts]
        if not (all(self.clear(p) for p in parts) and self.clear(ends[0], (a,)) and self.clear(ends[1], (b,))):
            return None
        for x0, x1, z0, z1 in ends:
            tiles |= {(x, z) for x in range(x0, x1) for z in range(z0, z1)}
        box, cuts = parts_of(tiles, False)
        return box, cuts, parts + ends

    def style(self, a, side_a, b, side_b, points):
        """A curved corridor along a route, with something extra if that fits; None if no curve does."""
        rng, straight = self.rng, len(points) == 2
        start, end = points[0], points[-1]
        upright, length = side_a in "NS", sum(math.dist(p, q) for p, q in zip(points, points[1:]))
        aligned = straight and (start[0] == end[0] or start[1] == end[1])
        if aligned and length < 8:
            return None
        extras = [rng.choice(["hall", "alcoves", "wide"] if length >= 16 else ["wide"])] if length >= 12 and rng.random() < 0.6 else []
        for extra in extras + [None]:
            for _ in range(3):
                if straight:
                    bow = rng.choice([-1, 1]) * rng.uniform(2, min(7, length / 3)) if aligned else 0
                    line = swing(start, end, upright, bow)
                else:
                    line = sample(points, rng.uniform(4, 16))
                shaped = self.curve(a, side_a, b, side_b, line, extra)
                if shaped:
                    return shaped
        return None

    def join_curve(self, a, side_a, b, side_b, shaped):
        self.join(a, side_a, b, side_b, [shaped[0]], CORRIDOR)
        name = self.corridors[-1]
        self.cuts[name], self.parts[name] = shaped[1:]

    def join(self, a, side_a, b, side_b, pieces, door=None):
        names = []
        for box in pieces:
            name = f"Corridor{len(self.corridors) + 1}"
            self.corridors.append(name)
            self.boxes[name] = box
            names.append(name)
        chain = [a] + names + [b]
        self.links += [(p, q, door) for p, q in zip(chain, chain[1:])]
        del self.free[a][side_a], self.free[b][side_b]
        self.next[a].add(b)
        self.next[b].add(a)

    def edge(self, name, side):
        """The grid line a room's side is on."""
        return self.boxes[name]["WENS".index(side)]

    def pull(self, name):
        """Where a room would like to be, as the sum of its box's sides (twice its middle)."""
        def middle(n):
            x0, x1, z0, z1 = self.boxes[n]
            return x0 + x1, z0 + z1
        if "Atrium" not in self.rooms:
            return middle("Lobby")
        court, lobby = middle("Atrium"), middle("Lobby")
        if name == "Kitchen":
            return middle("Cafeteria")
        if ZONE[name] == "front":
            return lobby
        if ZONE[name] == "staff":  # with the first staff room, which goes across the court from the Lobby
            first = next((n for n in self.rooms if ZONE[n] == "staff"), None)
            return middle(first) if first else tuple(2 * c - l for c, l in zip(court, lobby))
        return court

    def grow(self, room, parents=None, sides="NSWE"):
        """Puts a room at the end of a corridor off a placed one, close to the court."""
        rng, best = self.rng, None
        own, (px, pz) = ports(room), self.pull(room["name"])
        spots = [(n, s) for n in (parents or self.rooms) for s in self.free[n] if s in sides and OPPOSITE[s] in own]
        # Nothing goes far south of the entrance, but the court is too deep to stand beside it otherwise.
        south = self.boxes["Lobby"][3] + (16 if room["name"] == "Atrium" else 6)
        swung = room["name"] not in ("Atrium", "Kitchen") and rng.random() < 0.45
        for _ in range(80 if spots else 0):
            parent, side = rng.choice(spots)
            length, line, mid = rng.randint(8, 12) if swung else rng.randint(2, 7), self.edge(parent, side), self.free[parent][side]
            offset = mid - own[OPPOSITE[side]] + (rng.randint(-8, 8) if swung else 0)
            if side in "NS":
                x, z = offset, line - length - room["d"] if side == "N" else line + length
                hall = (mid - HALF, mid + HALF, *sorted((line, line - length if side == "N" else line + length)))
            else:
                x, z = line - length - room["w"] if side == "W" else line + length, offset
                hall = (*sorted((line, line - length if side == "W" else line + length)), mid - HALF, mid + HALF)
            box = (x, x + room["w"], z, z + room["d"])
            if box[3] > south or not self.clear(box, gap=2) or not swung and not self.clear(hall, (parent,)):
                continue
            cost = abs(box[0] + box[1] - px) + abs(box[2] + box[3] - pz) + rng.random() * 40
            if best is None or cost < best[0]:
                best = (cost, parent, side, x, z, hall)
        if best is None:
            return False
        _, parent, side, x, z, hall = best
        self.put(room, x, z)
        if swung:
            other = OPPOSITE[side]
            ends = [(self.free[n][s], self.edge(n, s))[::1 if s in "NS" else -1] for n, s in ((parent, side), (room["name"], other))]
            shaped = self.style(parent, side, room["name"], other, ends)
            if shaped:
                self.join_curve(parent, side, room["name"], other, shaped)
                return True
            for table in (self.rooms, self.boxes, self.free, self.next):
                del table[room["name"]]
            return False
        self.join(parent, side, room["name"], OPPOSITE[side], [hall])
        return True

    def walks(self, a):
        """room -> corridors to walk to it from room a."""
        found, ring = {a: 0}, [a]
        for r in ring:
            for o in self.next[r]:
                if o not in found:
                    found[o] = found[r] + 1
                    ring.append(o)
        return found

    def routes(self, a, sa, b, sb):
        """Ways to join two free walls: (the middle line's points, the boxes of a square-cornered corridor or None)."""
        if sa in "WE" and sb in "NS":
            return [(points[::-1], pieces[::-1]) for points, pieces in self.routes(b, sb, a, sa)]
        ea, eb, pa, pb = self.edge(a, sa), self.edge(b, sb), self.free[a][sa], self.free[b][sb]
        da, db = (-1 if s in "NW" else 1 for s in (sa, sb))
        if (sa in "NS") != (sb in "NS"):
            # An L: a's corridor runs past the turn, b's meets its side.
            if (pb - ea) * da < HALF + 1 or (pa - eb) * db < HALF + 1:
                return []
            return [([(pa, ea), (pa, pb), (eb, pb)],
                     [(pa - HALF, pa + HALF, *sorted((ea, pb + da * HALF))),
                      (*sorted((eb, pa - db * HALF)), pb - HALF, pb + HALF)])]
        if sb != OPPOSITE[sa] or (eb - ea) * da < 2:
            return []
        flip, turned = (lambda box: box) if sa in "NS" else (lambda box: box[2:] + box[:2]), 1 if sa in "NS" else -1
        if pa == pb:
            return [([(pa, ea)[::turned], (pb, eb)[::turned]], [flip((pa - HALF, pa + HALF, *sorted((ea, eb))))])]
        if abs(pa - pb) < CORRIDOR + JOG:  # too small a sidestep for square corners, not for an S
            return [([(pa, ea)[::turned], (pb, eb)[::turned]], None)] if abs(eb - ea) >= max(6, abs(pa - pb)) else []
        # A Z: out of both walls, joined across at any depth between them.
        low, high = min(pa, pb) + HALF, max(pa, pb) - HALF
        return [([p[::turned] for p in ((pa, ea), (pa, turn), (pb, turn), (pb, eb))],
                 [flip((pa - HALF, pa + HALF, *sorted((ea, turn + da * HALF)))),
                  flip((low, high, turn - HALF, turn + HALF)),
                  flip((pb - HALF, pb + HALF, *sorted((eb, turn - da * HALF))))])
                for turn in range(min(ea, eb) + HALF + 1, max(ea, eb) - HALF)]

    def fits(self, a, b, pieces):
        last = len(pieces) - 1
        return all(self.clear(p, ((a,) if i == 0 else ()) + ((b,) if i == last else ())) for i, p in enumerate(pieces))

    def add_loop(self, need_dead_end):
        best, names = None, list(self.rooms)
        for i, a in enumerate(names):
            walks = self.walks(a)
            for b in names[i + 1:]:
                if b in self.next[a] or (need_dead_end and min(len(self.next[a]), len(self.next[b])) > 1):
                    continue
                walk = walks[b]
                if not need_dead_end and walk < 3:
                    continue
                for sa in self.free[a]:
                    for sb in self.free[b]:
                        for points, pieces in self.routes(a, sa, b, sb):
                            length = sum(math.dist(p, q) for p, q in zip(points, points[1:]))
                            cost = length - 6 * walk
                            if length > 60 or best and cost >= best[0]:
                                continue
                            if pieces is None:  # only an S fits here
                                shaped = self.style(a, sa, b, sb, points)
                                if shaped:
                                    best = (cost, a, sa, b, sb, points, shaped)
                            elif self.fits(a, b, pieces):
                                best = (cost, a, sa, b, sb, points, pieces)
        if best is None:
            return False
        _, a, sa, b, sb, points, found = best
        shaped = found if isinstance(found, tuple) else self.rng.random() < 0.9 and self.style(a, sa, b, sb, points)
        if shaped:
            self.join_curve(a, sa, b, sb, shaped)
        else:
            self.join(a, sa, b, sb, found)
        return True


def attempt(rng, plan, names):
    m = Museum(rng)
    lobby = make_room(rng, "Lobby")
    m.put(lobby, -lobby["w"] // 2, 21)
    x, _, _, z = m.boxes["Lobby"]
    m.boxes["Elevator"] = (-2, 2, z, z + 4)
    del m.free["Lobby"]["S"]
    others = list(names)
    start = "Lobby"
    if plan == "beyond":
        start = next(n for n in others if ZONE[n] == "gallery")
        others.remove(start)
        if not m.grow(make_room(rng, start)):
            return None
    if not m.grow(make_room(rng, "Atrium"), [start], {"north": "N", "beside": "WE", "beyond": "NWE"}[plan]):
        return None
    for name in others:
        if not any(m.grow(make_room(rng, name)) for _ in range(4)):
            return None
    while any(len(n) < 2 for n in m.next.values()) and m.add_loop(True):
        pass
    for _ in range(rng.randint(1, 4) + len(m.rooms) // 10):
        m.add_loop(False)
    return m


def bottlenecks(m):
    """How many rooms are the only way into part of the museum."""
    count = 0
    for room in m.next:
        rest = set(m.next) - {room}
        seen = {next(iter(m.next[room]))}
        stack = list(seen)
        while stack:
            found = m.next[stack.pop()] - seen - {room}
            seen |= found
            stack += found
        count += seen != rest
    return count


def score(m):
    """Lower is better: dead ends, bottlenecks, then the ground the museum takes up."""
    dead_ends = sum(len(n) < 2 for n in m.next.values())
    b = list(m.boxes.values())
    return dead_ends, bottlenecks(m), (max(x[1] for x in b) - min(x[0] for x in b)) * (max(x[3] for x in b) - min(x[2] for x in b))


def generate(seed, count=DEFAULT_ROOMS):
    rng = random.Random(seed)
    plan, tries = rng.choice(["north", "beside", "beyond"]), []
    names = pick_rooms(rng, count)
    # A second to fourth round only when the first gave nothing without a weak spot.
    for _ in range(4):
        tries += [m for m in (attempt(rng, plan, names) for _ in range(ATTEMPTS)) if m]
        if tries and score(min(tries, key=score))[:2] == (0, 0):
            break
    if not tries:
        raise ValueError("No layout fits that seed: try another.")
    return min(tries, key=score)


def to_lua(game, seed, count=DEFAULT_ROOMS):
    """The game's GridLayout.lua text with a generated plan in it."""
    m = generate(seed, count)
    color = {}
    for line in game.splitlines():
        if line.startswith("\troom(") and "Color3" in line:
            color[line.split('"')[1]] = line[line.index("Color3"):line.rindex(")")]
    spaces, cuts = [], []
    for name, room in m.rooms.items():
        x0, x1, z0, z1 = m.boxes[name]
        spaces.append(f'\troom("{name}", {x0}, {x1}, {z0}, {z1}, {room["height"]}{", " + color[name] if name in color else ""}),')
        cuts += [f'\tcut("{name}", {x0 + a}, {x0 + b}, {z0 + c}, {z0 + d}),' for a, b, c, d in room["cuts"]]
    # The Reading Room drum in the middle of the court, and the lift behind the Front Hall.
    x0, x1, z0, z1 = m.boxes["Atrium"]
    cx, cz, r = (x0 + x1) // 2, (z0 + z1) // 2, m.rooms["Atrium"]["drum"]
    spaces.append(f'''\t{{
		name = "HallOfLegends",
		kind = "Room",
		x0 = {cx - r},
		x1 = {cx + r},
		z0 = {cz - r},
		z1 = {cz + r},
		height = 28,
		color = Color3.fromRGB(46, 44, 50),
		circle = {{ cx = {cx}, cz = {cz}, radius = {r} }},
		inside = "Atrium",
	}},''')
    x0, x1, z0, z1 = m.boxes["Elevator"]
    spaces.append(f'\troom("Elevator", {x0}, {x1}, {z0}, {z1}, 16, {color["Elevator"]}),')
    spaces += ['\tcorridor("%s", %d, %d, %d, %d),' % (n, *m.boxes[n]) for n in m.corridors]
    cuts += [f'\tcut("{n}", {m.boxes[n][0] + a}, {m.boxes[n][0] + b}, {m.boxes[n][2] + c}, {m.boxes[n][2] + d}),'
             for n in m.corridors for a, b, c, d in m.cuts.get(n, ())]
    links = [f'\tlink("{a}", "{b}"{f", {door}" if door else ""}),' for a, b, door in m.links]
    links += [f'\tlink("Atrium", "HallOfLegends", 4, 16, "{side}"),' for side in "NS"]
    links.append('\tlink("Lobby", "Elevator", 2, 12),')

    def fill(text, start, end, lines):
        i = text.index(start) + len(start)
        return text[:i] + "\n".join(lines) + "\n" + text[text.index(end, i):]

    lua = fill(game, "Layout.Spaces = {\n", "} :: { Space }", spaces)
    lua = fill(lua, "Layout.Links = {\n", "} :: { Link }", links)
    helper = '''-- Tiles taken out of a space's box, for spaces that aren't rectangles.
local function cut(name: string, x0: number, x1: number, z0: number, z1: number)
	return { name = name, x0 = x0, x1 = x1, z0 = z0, z1 = z1 }
end

Layout.Cuts = {
''' + "".join(c + "\n" for c in cuts) + "}\n\n"
    lua = lua.replace("local function link(", helper + "local function link(", 1)
    return lua.replace("local Layout = {}\n", f"local Layout = {{}}\n\nLayout.Seed = {seed} -- generated by tools/level-viewer\nLayout.Rooms = {count} -- how many it was asked for\n", 1)
