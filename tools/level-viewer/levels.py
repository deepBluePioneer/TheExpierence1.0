"""Floor heights: rooms stand higher or lower, and the corridors between them get stairs.

A room is all on one level, kept in the draft as Layout.Floors (studs, in steps
of STEP; a room not listed is at 0). Doorways are always level. A corridor with
two doors can hold one flight of stairs, across its full width, in its longest
straight stretch; the rest of it is level. How long that stretch is limits how
far apart the two ends can be.

`g` is what tools/grid_plan.py leaves behind: tiles, doors, info...
"""
import random, re

STEP = 4  # studs: one tile, so wall and painting cells stay on the grid
RISE = 2  # studs a flight climbs per tile (1-stud steps, 2 studs deep)
MAX_CLIMB = 12  # studs, for one flight
TRIES = 8  # sets of heights tried for a generated level; the one with the most stairs is kept
# The heights a generated room may ask for; it gets the nearest its corridors can reach.
WANTED = {"gallery": [-8, -4, 4, 8, 8, 12], "front": [0, 0, 4], "staff": [-12, -8, -8, -4]}


def read(lua):
    block = re.search(r"^Layout\.Floors = \{.*?^\}", lua, re.M | re.S)
    return {name: int(y) for name, y in re.findall(r"^\t(\w+) = (-?\d+),", block[0], re.M)} if block else {}


def write(lua, floors):
    lua = re.sub(r"^Layout\.Floors = \{.*?^\}\n", "", lua, flags=re.M | re.S)
    lines = "".join(f"\t{name} = {y},\n" for name, y in sorted(floors.items()) if y)
    block = "Layout.Floors = { -- studs: rooms not at 0 (tools/level-viewer/levels.py puts the stairs between)\n" + lines + "}\n"
    return re.sub(r"^((?:local Layout = \{\}\n)(?:\n?Layout\.(?:Seed|Rooms) = .*\n)*)", lambda m: m[1] + (block if lines else ""), lua, count=1, flags=re.M)


def doorways(g):
    """space -> its doors, each (the space beyond, [its tiles just inside])."""
    found = {}
    for a, b, axis, line, s0, s1 in g["openings"]:
        for name, other in ((a, b), (b, a)):
            tiles = []
            for s in range(s0, s1):
                pair = ((s, line - 1), (s, line)) if axis == "x" else ((line - 1, s), (line, s))
                tiles += [t for t in pair if g["tiles"].get(t) == name]
            found.setdefault(name, []).append((other, tiles))
    return found


def stretch(own, doors):
    """A corridor's longest straight stretch clear of its doors: (axis, along0, along1, across0, across1).
    axis is the way it runs: "z" = north to south."""
    at_door = {t for _, tiles in doors for t in tiles}
    best = None
    for axis in "xz":
        rows = {}
        for i, j in own:
            along, across = (i, j) if axis == "x" else (j, i)
            rows.setdefault(along, []).append(across)
        runs = set()
        for along, line in rows.items():
            line.sort()
            start = 0
            for k in range(1, len(line) + 1):
                if k == len(line) or line[k] != line[k - 1] + 1:
                    s0, s1 = line[start], line[k - 1] + 1
                    if not any(((along, s) if axis == "x" else (s, along)) in at_door for s in range(s0, s1)):
                        runs.add((s0, s1, along))
                    start = k
        for s0, s1, along in runs:
            if (s0, s1, along - 1) in runs:
                continue
            end = along
            while (s0, s1, end) in runs:
                end += 1
            # A flat tile where it bends or narrows, so the stairs open onto their full width.
            wide = lambda a: all(((a, s) if axis == "x" else (s, a)) in own for s in range(s0, s1))
            along, end = along + (not wide(along - 1)), end - (not wide(end))
            if along >= end:
                continue
            if best and end - along <= best[2] - best[1]:
                continue
            across = {(a, s) if axis == "x" else (s, a) for a in range(along, end) for s in range(s0, s1)}
            if not doors[1][1] or set(doors[1][1]) & side_of(own - across, doors[0][1]):
                continue  # there's a way round it
            best = (axis, along, end, s0, s1)
    return best


def side_of(tiles, start):
    """The tiles joined to these ones."""
    seen = {t for t in start if t in tiles}
    todo = list(seen)
    while todo:
        i, j = todo.pop()
        for t in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
            if t in tiles and t not in seen:
                seen.add(t)
                todo.append(t)
    return seen


class Levels:
    def __init__(self, g):
        self.g = g
        self.doors = doorways(g)
        self.own = {}
        for t, name in g["tiles"].items():
            self.own.setdefault(name, set()).add(t)
        # Places that must be level with each other, and the climbs between them.
        # A place is (space, 0), or (corridor, 0) and (corridor, 1): its two ends.
        self.stretch, group = {}, {}
        for name, info in g["info"].items():
            group[name, 0] = (name, 0)
            doors = self.doors.get(name, [])
            if info["kind"] == "Corridor" and len(doors) == 2 and name in self.own:
                found = stretch(self.own[name], doors)
                if found:
                    self.stretch[name] = found
                    group[name, 1] = (name, 1)

        def root(p):
            while group[p] != p:
                p = group[p]
            return p
        for name, info in g["info"].items():
            if info["inside"]:
                group[root((name, 0))] = root((info["inside"], 0))
            for k, (other, tiles) in enumerate(self.doors.get(name, [])):
                here = (name, k if name in self.stretch else 0)
                there = [n for n, (o, _) in enumerate(self.doors[other]) if o == name][0] if other in self.stretch else 0
                group[root(here)] = root((other, there))
        self.root = root
        places = {root(p) for p in group}
        far = 10 ** 6
        self.reach = {(a, b): 0 if a == b else far for a in places for b in places}
        for name in self.stretch:
            a, b = root((name, 0)), root((name, 1))
            self.reach[a, b] = self.reach[b, a] = min(self.reach[a, b], self.climb(name))
        for k in places:
            for a in places:
                if self.reach[a, k] < far:
                    for b in places:
                        self.reach[a, b] = min(self.reach[a, b], self.reach[a, k] + self.reach[k, b])

    def climb(self, corridor):
        _, a, b, _, _ = self.stretch[corridor]
        return min(MAX_CLIMB, (b - a) * RISE // STEP * STEP)

    def fit(self, at, place, wanted):
        """The height nearest `wanted` that stairs can join to every place already in `at`."""
        low = max([y - self.reach[place, p] for p, y in at.items()], default=wanted)
        high = min([y + self.reach[place, p] for p, y in at.items()], default=wanted)
        return max(low, min(high, wanted))

    def choose(self, seed, zones):
        """Heights for a generated level -> {room: studs}. The Lobby and the court stay at 0."""
        rng = random.Random(f"floors {seed}")
        rooms = [n for n, info in self.g["info"].items() if info["kind"] == "Room"]
        best, most = {}, -1
        for _ in range(TRIES):
            at = {self.root((name, 0)): 0 for name in ("Lobby", "Atrium") if name in rooms}
            rng.shuffle(rooms)
            for name in rooms:
                place = self.root((name, 0))
                if place not in at:
                    at[place] = self.fit(at, place, rng.choice(WANTED.get(zones.get(name), [0])))
            ends = [[at.get(self.root((name, k)), 0) for k in (0, 1)] for name in self.stretch]
            count = sum(a != b for a, b in ends)
            if count > most:
                best, most = {name: at[self.root((name, 0))] for name in rooms}, count
        return best

    def build(self, floors):
        """-> ({space: floor}, stairs, warnings). A corridor's floor is that of its first door's end;
        stairs: {name, axis, a0, a1, b0, b1, y0, y1, beyond}: tiles a0..a1 along and b0..b1 across,
        from y0 up or down to y1, and the corridor's tiles past the y1 end."""
        info, at, warnings = self.g["info"], {}, []
        rooms = [n for n in info if info[n]["kind"] == "Room"]
        for name in rooms:
            at.setdefault(self.root((name, 0)), floors.get(name, 0))
        for name in info:  # where two corridors meet
            for k in range(2 if name in self.stretch else 1):
                place = self.root((name, k))
                if place not in at:
                    near = min(at, key=lambda p: self.reach[place, p])
                    at[place] = self.fit(at, place, at[near])
        level = {name: at[self.root((name, 0))] for name in info}
        stairs = []
        for name, (axis, a, b, b0, b1) in self.stretch.items():
            y0, y1 = level[name], at[self.root((name, 1))]
            if y0 == y1:
                continue
            ends = " and ".join(o for o, _ in self.doors[name])
            if abs(y1 - y0) > self.climb(name):
                warnings.append(f"{name} is too short for stairs between {ends}: it can climb {self.climb(name)} studs, not {abs(y1 - y0)}")
                # Drawn anyway, as steep as it takes.
            n = min(b - a, abs(y1 - y0) // RISE)
            a0 = a + (b - a - n) // 2
            flight = {(i, j) for i, j in self.own[name] if a0 <= (i if axis == "x" else j) < a0 + n and b0 <= (j if axis == "x" else i) < b1}
            beyond = side_of(self.own[name] - flight, self.doors[name][1][1])
            before = any(((a0 - 1, s) if axis == "x" else (s, a0 - 1)) in beyond for s in range(b0, b1))
            low, high = (y1, y0) if before else (y0, y1)  # the floor at the a0 end, then at the a1 end
            stairs.append({"name": name, "axis": axis, "a0": a0, "a1": a0 + n, "b0": b0, "b1": b1,
                           "y0": low, "y1": high, "beyond": sorted(beyond), "past": y1})
        for name in rooms:
            if floors.get(name, 0) != level[name]:
                warnings.append(f"{name}'s floor is {level[name]}, not {floors.get(name, 0)}: nothing between it and a room at {level[name]} has space for stairs")
        return level, stairs, warnings
