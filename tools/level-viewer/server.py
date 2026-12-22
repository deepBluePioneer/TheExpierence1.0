"""Level viewer: step through and edit the grid level's layout in the browser.

    python3 tools/level-viewer/server.py     # then open http://localhost:8766

Edits never touch the game: the first one copies GridLayout.lua to draft.lua
(beside this file), and every edit changes that copy only. The draft is the
same Lua module, so it can be compared with, or copied over, the game's by hand.

Runs tools/grid_plan.py (GridMap's Python twin) on every request for the
walls, doorways, posts and problems. New levels come from generate.py; floor
heights and stairs are levels.py's. The paintings are those the art review
(tools/art-review) lets hang, from assets/art; without them the walls stay bare.
"""
import contextlib, importlib, importlib.util, io, json, os, re, runpy, sys, traceback, urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer

import generate, levels

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
PLAN = os.path.join(TOOLS, "grid_plan.py")
GAME = os.path.join(os.path.dirname(TOOLS), "src/ReplicatedStorage/Shared/GridLevel/GridLayout.lua")  # only ever read
CONFIG = os.path.join(os.path.dirname(TOOLS), "src/ReplicatedStorage/Shared/GridConfig.lua")  # only ever read
DRAFT = os.path.join(HERE, "draft.lua")
REVIEW = os.path.join(TOOLS, "art-review/server.py")  # knows every artwork and which may hang
PORT = 8766
PAGES = {"/": ("index.html", "text/html"), "/scene.js": ("scene.js", "text/javascript"),
         "/walls.js": ("walls.js", "text/javascript"), "/proving.mjs": ("proving.mjs", "text/javascript"),
         "/proving_rules.mjs": ("proving_rules.mjs", "text/javascript"), "/proving_grounds.json": ("proving_grounds.json", "application/json"),
         "/night_monster.json": ("night_monster.json", "application/json"),
         **{f"/{name}.mjs": (f"{name}.mjs", "text/javascript") for name in ("monster", "monster_view", "nav", "roblox", "luau", "hunt_view", "museum", "museum_view", "night", "night_view")}}
FILES = re.compile(r"/((?:vendor/three|textures)/\w[\w.]*\.(js|jpg))")  # Three.js 0.188.0, from npm; the game's materials

# The monster's code: the viewer's changed copy of a file (monster/, laid out as src/ is) or else the game's own.
MONSTER = re.compile(r"/game/((?:\w+/)+\w+\.lua)")
SRC, CHANGED = os.path.join(os.path.dirname(TOOLS), "src"), os.path.join(HERE, "monster")  # src: only ever read

# New rooms' colours by zone (grid_plan.py colours the game's own).
ZONE_COLOR = {"gallery": "#f1d9b0", "front": "#f4e3a1", "staff": "#ccd3d8"}

undo = []  # earlier drafts, oldest first (None: there was no draft)


def read_draft():
    if not os.path.exists(DRAFT):
        return None
    with open(DRAFT) as f:
        return f.read()


def write_draft(text):
    if text is not None:
        with open(DRAFT, "w") as f:
            f.write(text)
    elif os.path.exists(DRAFT):
        os.remove(DRAFT)


def paint_settings():
    """The game's painting grid settings (GridConfig's Painting*)."""
    with open(CONFIG) as f:
        lua = f.read()

    def number(name):
        return float(re.search(rf"^\tPainting{name} = ([\d.]+)", lua, re.M)[1])
    return {
        "bottom": number("Bottom"), "topEdge": number("TopEdge"), "maxWide": number("MaxWide"),
        "maxHigh": number("MaxHigh"), "gap": number("Gap"), "seed": number("Seed"), "minCorridor": number("MinCorridor"),
        "none": re.findall(r'"(\w+)"', re.search(r"^\tPaintingNone = (.*)", lua, re.M)[1]),
    }


def plan():
    sys.argv = [PLAN, os.devnull, DRAFT if os.path.exists(DRAFT) else GAME]  # its SVG isn't needed here
    with contextlib.redirect_stdout(io.StringIO()):
        return runpy.run_path(PLAN)


def layout():
    draft, g = os.path.exists(DRAFT), plan()
    floors, stairs, warnings = levels.Levels(g).build(levels.read(g["LUA"]))
    top = dict(floors)  # corridors have one flat ceiling, over the higher end
    for s in stairs:
        top[s["name"]] = max(s["y0"], s["y1"])
    boxes = {r[0]: r[1:5] for r in g["ROOMS"]}
    for name, (cx, cz), radius, _, _ in g["CIRCLES"]:
        boxes[name] = (cx - radius, cx + radius, cz - radius, cz + radius)
    spaces = []
    for name, info in g["info"].items():
        spaces.append({
            "name": name, "kind": info["kind"], "height": info["h"], "inside": info["inside"], "box": boxes[name],
            "floor": floors[name], "top": top[name] + info["h"],
            "color": g["special"].get(name) or ZONE_COLOR.get(generate.ZONE.get(name), g["COL"][info["kind"]]),
            # A round or shaped room's tiles; the others fill their box.
            "tiles": [t for t, r in g["tiles"].items() if r == name] if info["inside"] or name in g["CUTS"] else None,
        })
    seed, rooms = (re.search(rf"^Layout\.{key} = (\d+)", g["LUA"], re.M) for key in ("Seed", "Rooms"))
    return {
        "seed": seed and int(seed[1]), "rooms": rooms and int(rooms[1]), "draft": draft, "canUndo": bool(undo),
        "tile": g["TILE"], "paint": paint_settings(), "spaces": spaces, "stairs": stairs, "edges": list(g["edges"]),
        "links": [link[:2] for link in g["LINKS"]],
        "openings": [{"a": a, "b": b, "axis": axis, "line": line, "s0": s0, "s1": s1,
                      "height": g["doors"][(axis, s0, line) if axis == "x" else (axis, line, s0)][2]}
                     for a, b, axis, line, s0, s1 in g["openings"]],
        "posts": g["posts"], "problems": g["problems"], "warnings": g["warnings"] + warnings,
    }


# ---------------------------------------------------------------- Paintings
def jpeg_size(path):
    """(width, height), or None if it isn't a JPEG."""
    with open(path, "rb") as f:
        if f.read(2) != b"\xff\xd8":
            return None
        while True:
            mark = f.read(4)
            if len(mark) < 4 or mark[0] != 0xFF:
                return None
            if 0xC0 <= mark[1] <= 0xCF and mark[1] not in (0xC4, 0xC8, 0xCC):  # the frame's header
                size = f.read(5)
                return int.from_bytes(size[3:5], "big"), int.from_bytes(size[1:3], "big")
            f.seek(int.from_bytes(mark[2:4], "big") - 2, 1)


files = {}  # artwork id -> its image file


def art():
    """The artworks that may hang, as the art review has them now, each once."""
    files.clear()
    if not os.path.isdir(os.path.join(os.path.dirname(TOOLS), "assets/art/review")):
        return []
    spec = importlib.util.spec_from_file_location("art_review", REVIEW)
    review = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(review)
    found, seen = [], set()
    for item in review.ITEMS:
        path, work = os.path.join(review.ROOT, item["image"]), (item["title"], item["artist"])
        if not item["hang"] or not os.path.isfile(path) or item["title"] and work in seen:
            continue
        size = jpeg_size(path)
        if size:
            seen.add(work)
            files[item["id"]] = path
            found.append({"id": item["id"], "set": item["set"], "title": item["title"] or item["name"],
                          "artist": item["artist"], "aspect": size[0] / size[1]})
    return found


# ---------------------------------------------------------------- Edits to the Lua text
LINK = re.compile(r'^\tlink\("(\w+)", "(\w+)"(.*?)\),.*\n', re.M)


def sub_once(pattern, new, lua):
    lua, n = re.subn(pattern, new, lua, count=1, flags=re.M | re.S)
    if n == 0:
        raise ValueError("Couldn't find that in the layout file.")
    return lua


def is_circle(lua, name):
    return f'\n\t\tname = "{name}",' in lua


def exists(lua, name):
    return is_circle(lua, name) or re.search(rf'^\t(room|corridor)\("{name}",', lua, re.M) is not None


def set_box(lua, name, box):
    x0, x1, z0, z1 = box
    if x1 <= x0 or z1 <= z0:
        raise ValueError("A space must be at least 1 tile each way.")
    return sub_once(rf'^(\t(?:room|corridor)\("{name}"), -?\d+, -?\d+, -?\d+, -?\d+',
                    rf"\g<1>, {x0}, {x1}, {z0}, {z1}", lua)


def map_cuts(lua, name, change):
    """Runs change(box) on each box cut out of a room; None drops the cut."""
    def new(m):
        box = change([int(n) for n in m[1].split(", ")])
        return "" if box is None else '\tcut("%s", %d, %d, %d, %d),\n' % (name, *box)
    return re.sub(rf'^\tcut\("{name}", ([-\d, ]+)\),\n', new, lua, flags=re.M)


def get_box(lua, name):
    m = re.search(rf'^\t(?:room|corridor)\("{name}", (-?\d+), (-?\d+), (-?\d+), (-?\d+)', lua, re.M)
    if not m:
        raise ValueError(f"{name} can't be resized.")
    return [int(n) for n in m.groups()]


def resize(lua, name, box):
    """Changes a room's box; a cut on a side that moves goes with it, the same size."""
    old = get_box(lua, name)

    def follow(cut):
        cut = list(cut)
        for low in (0, 2):
            on_low, on_high = cut[low] == old[low], cut[low + 1] == old[low + 1]
            by = box[low] - old[low] if on_low else box[low + 1] - old[low + 1] if on_high else 0
            cut[low], cut[low + 1] = max(cut[low] + by, box[low]), min(cut[low + 1] + by, box[low + 1])
        return cut if cut[0] < cut[1] and cut[2] < cut[3] else None
    return map_cuts(set_box(lua, name, box), name, follow)


def shift(lua, name, dx, dz):
    lua = map_cuts(lua, name, lambda c: (c[0] + dx, c[1] + dx, c[2] + dz, c[3] + dz))
    if not is_circle(lua, name):
        box = get_box(lua, name)
        return set_box(lua, name, (box[0] + dx, box[1] + dx, box[2] + dz, box[3] + dz))
    block = re.search(rf'\n\t\tname = "{name}",.*?\n\t\}}', lua, re.S)
    moved = re.sub(r"\b([xz][01]|cx|cz) = (-?\d+)",
                   lambda m: f"{m[1]} = {int(m[2]) + (dx if 'x' in m[1] else dz)}", block[0])
    return lua[:block.start()] + moved + lua[block.end():]


def edit(lua, op):
    kind = op["op"]
    if kind == "unlink":
        m = list(LINK.finditer(lua))[int(op["index"])]
        return lua[:m.start()] + lua[m.end():]
    if kind == "link":
        a, b = op["a"], op["b"]
        if a == b or not (exists(lua, a) and exists(lua, b)):
            raise ValueError("Pick two different spaces.")
        if is_circle(lua, a):
            a, b = b, a
        used = [m[3] for m in LINK.finditer(lua) if {m[1], m[2]} == {a, b}]
        extra = ""
        if is_circle(lua, b):  # a round room's doors are on its north or south side
            free = [s for s in "NS" if not any(f'"{s}"' in u for u in used)]
            if not free:
                raise ValueError(f"{b} already has its north and south doors.")
            extra = f', 4, 16, "{free[0]}"'
        elif used:
            raise ValueError(f"{a} and {b} are already connected.")
        return sub_once(r"^\} :: \{ Link \}", f'\tlink("{a}", "{b}"{extra}),\n}} :: {{ Link }}', lua)

    name = op["name"]
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name):
        raise ValueError("Use letters and numbers only, starting with a letter.")
    if kind == "add":
        if exists(lua, name):
            raise ValueError(f"There is already a space called {name}.")
        new = f'\troom("{name}", 0, 1, 0, 1, 24),' if op["kind"] == "Room" else f'\tcorridor("{name}", 0, 1, 0, 1),'
        lua = sub_once(r"^\} :: \{ Space \}", new + "\n} :: { Space }", lua)
        return set_box(lua, name, [int(n) for n in op["box"]])
    if not exists(lua, name):
        raise ValueError(f"There is no space called {name}.")
    inner = [m[1] for m in re.finditer(r'\n\t\tname = "(\w+)",.*?\n\t\}', lua, re.S) if f'inside = "{name}"' in m[0]]
    if kind == "move":
        for n in [name] + inner:  # a round room goes along with the room around it
            lua = shift(lua, n, int(op["dx"]), int(op["dz"]))
        return lua
    if kind == "box":
        return resize(lua, name, [int(n) for n in op["box"]])
    if kind == "floor":
        floors, joined, todo = levels.read(lua), set(), [name]
        while todo:  # rooms with a door straight between them share a level
            n = todo.pop()
            joined.add(n)
            for m in LINK.finditer(lua):
                if n in (m[1], m[2]):
                    other = m[2] if n == m[1] else m[1]
                    if other not in joined and not re.search(rf'^\tcorridor\("{other}",', lua, re.M):
                        todo.append(other)
        for n in joined:
            floors[n] = round(int(op["floor"]) / levels.STEP) * levels.STEP
        return levels.write(lua, floors)
    if kind == "height":
        height = int(op["height"])
        if height < 4:
            raise ValueError("Height must be at least 4 studs.")
        if is_circle(lua, name):
            return sub_once(rf'(\n\t\tname = "{name}",.*?\n\t\theight = )\d+', rf"\g<1>{height}", lua)
        return sub_once(rf'^(\troom\("{name}", -?\d+, -?\d+, -?\d+, -?\d+, )\d+', rf"\g<1>{height}", lua)
    if kind == "delete":
        if re.search(rf'^Layout\.(Start|Spawn) = "{name}"', lua, re.M):
            raise ValueError(f"{name} can't be deleted: the level starts or spawns there.")
        if inner:
            raise ValueError(f"Delete {inner[0]} first: it stands inside {name}.")
        if is_circle(lua, name):
            lua = sub_once(rf'^\t\{{\n\t\tname = "{name}",.*?\n\t\}},\n', "", lua)
        else:
            lua = sub_once(rf'^\t(room|corridor)\("{name}",[^\n]*\n', "", lua)
        lua = map_cuts(lua, name, lambda c: None)
        return LINK.sub(lambda m: "" if name in (m[1], m[2]) else m[0], lua)
    raise ValueError(f"Unknown edit {kind}.")


def apply(op):
    before = read_draft()
    if op["op"] == "undo":
        if undo:
            write_draft(undo.pop())
        return layout()
    if op["op"] == "reset":
        after = None
    else:
        with open(GAME) as f:
            game = f.read()
        if op["op"] == "generate":
            importlib.reload(generate)  # so changes to them show without a restart
            importlib.reload(levels)
            count = int(op["rooms"])
            if not generate.MIN_ROOMS <= count <= generate.MAX_ROOMS:
                raise ValueError(f"Rooms must be from {generate.MIN_ROOMS} to {generate.MAX_ROOMS}.")
            after = generate.to_lua(game, int(op["seed"]), count)
        elif op["op"] == "floors":  # new heights for the level as it is
            importlib.reload(levels)
            after = before or game
        else:
            after = edit(before or game, op)
    write_draft(after)
    undo.append(before)
    try:
        if op["op"] in ("generate", "floors"):
            write_draft(levels.write(after, levels.Levels(plan()).choose(int(op["seed"]), generate.ZONE)))
        return layout()
    except Exception:
        undo.pop()
        write_draft(before)
        raise


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body, kind="application/json", more={}):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Cache-Control", "no-store")
        for name, value in more.items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body if isinstance(body, bytes) else json.dumps(body).encode())

    def run(self, work):
        try:
            self.reply(200, work())
        except ValueError as e:
            self.reply(400, {"error": str(e)})
        except Exception:  # e.g. the Lua file is half-edited: show why
            self.reply(500, {"error": traceback.format_exc(limit=-1)})

    def do_GET(self):
        if self.path in PAGES:
            name, kind = PAGES[self.path]
            with open(os.path.join(HERE, name), "rb") as f:
                self.reply(200, f.read(), kind + "; charset=utf-8")
        elif (m := FILES.fullmatch(self.path)) and os.path.isfile(os.path.join(HERE, m[1])):
            with open(os.path.join(HERE, m[1]), "rb") as f:
                self.reply(200, f.read(), {"js": "text/javascript; charset=utf-8", "jpg": "image/jpeg"}[m[2]])
        elif (m := MONSTER.fullmatch(self.path)) and any(os.path.isfile(os.path.join(at, m[1])) for at in (CHANGED, SRC)):
            changed = os.path.isfile(os.path.join(CHANGED, m[1]))
            with open(os.path.join(CHANGED if changed else SRC, m[1]), "rb") as f:
                self.reply(200, f.read(), "text/plain; charset=utf-8", {"X-Changed": "1"} if changed else {})
        elif self.path == "/layout.json":
            self.run(layout)
        elif self.path == "/art.json":
            self.run(art)
        elif self.path.startswith("/art/") and urllib.parse.unquote(self.path[5:]) in files:
            with open(files[urllib.parse.unquote(self.path[5:])], "rb") as f:
                self.reply(200, f.read(), "image/jpeg")
        else:
            self.reply(404, {"error": "Not found"})

    def do_POST(self):
        # Only this page may edit: other sites can't send JSON here without a preflight, which isn't answered.
        if self.path != "/edit" or self.headers.get("Content-Type") != "application/json":
            return self.reply(404, {"error": "Not found"})
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.run(lambda: apply(json.loads(body)))

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    print(f"Level viewer: http://localhost:{PORT}")
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
