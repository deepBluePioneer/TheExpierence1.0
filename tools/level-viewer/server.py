"""Level viewer: step through and edit the grid level's layout in the browser.

    python3 tools/level-viewer/server.py     # then open http://localhost:8766

Edits never touch the game: the first one copies GridLayout.lua to draft.lua
(beside this file), and every edit changes that copy only. The draft is the
same Lua module, so it can be compared with, or copied over, the game's by hand.

This only keeps the draft and hands out files. What a level is, and how a new
one is made, is the game's own Luau (src/ServerStorage/Museum), which the page
runs itself (generator.mjs). The paintings are those the art review
(tools/art-review) lets hang, from assets/art; without them the walls stay bare.
"""
import importlib.util, json, os, re, traceback, urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
GAME = os.path.join(os.path.dirname(TOOLS), "src/ReplicatedStorage/Shared/GridLevel/GridLayout.lua")  # only ever read
DRAFT = os.path.join(HERE, "draft.lua")
ARTWORKS = os.path.join(os.path.dirname(TOOLS), "src/ServerStorage/Museum/Artworks.lua")
REVIEW = os.path.join(TOOLS, "art-review/server.py")  # knows every artwork and which may hang
PORT = 8766
PAGES = {"/": ("index.html", "text/html"), "/scene.js": ("scene.js", "text/javascript"),
         "/proving.mjs": ("proving.mjs", "text/javascript"),
         "/proving_rules.mjs": ("proving_rules.mjs", "text/javascript"), "/proving_grounds.json": ("proving_grounds.json", "application/json"),
         **{f"/{name}.mjs": (f"{name}.mjs", "text/javascript") for name in ("monster", "monster_view", "nav", "roblox", "luau", "hunt_view", "generator", "looks", "museum", "museum_view", "night", "night_view", "hunter", "hunt_words", "monster_page", "avatar", "walker", "first_person", "flame", "eggs", "hatchlings", "hatchery", "flame_view", "map_view", "mascot_view", "cast", "burning", "burn_view", "figure_view")},
         # the Theater's cast: the teardown's own models and show tapes (tools/animatronic), only ever read
         **{f"/animatronic/{name}.js": (f"../animatronic/{name}.js", "text/javascript") for name in ("machine", "rig", "cast", "kin", "dodo", "owl-kin", "owl", "maestro-kin", "maestro", "plain", "hatchery/brood", "hatchery/spider", "hatchery/spider-kin", "hatchery/egg", "hatchery/egg-kin")},
         # the game's copy of each figure beside its teardown model (tools/animatronic/plain.html)
         "/animatronic/plain.html": ("../animatronic/plain.html", "text/html")}
FILES = re.compile(r"/((?:vendor/three|textures)/\w[\w.]*\.(js|jpg))")  # Three.js 0.188.0, from npm; the game's materials

# The game's own Luau, which the page runs.
MONSTER = re.compile(r"/game/((?:\w+/)+\w+\.lua)")
SRC = os.path.join(os.path.dirname(TOOLS), "src")  # only ever read

# Particle pictures every Roblox client has. They are Roblox's, so they are read from the Studio on this computer, never copied here.
PARTICLES = re.compile(r"/particles/(\w+\.dds)")
STUDIO = "/Applications/RobloxStudio.app/Contents/Resources/content/textures/particles"

STEP = 4  # studs: floors are a tile apart, as in Heights.lua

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


def read_game():
    with open(GAME) as f:
        return f.read()


def layout():
    draft = read_draft()
    return {"lua": draft or read_game(), "draft": draft is not None, "canUndo": bool(undo)}


def generator():
    """The Luau the page makes museums with: { its path in src/: the text }."""
    folder = os.path.join(SRC, "ServerStorage/Museum")
    paths = [f"ServerStorage/Museum/{name}" for name in sorted(os.listdir(folder)) if name.endswith(".lua")]
    found = {}
    for path in paths + [f"ReplicatedStorage/Shared/{name}.lua" for name in ("GridConfig", "EggConfig", "EggModel", "EggFeel", "HatchlingConfig", "SwarmMind", "HatchlingPose", "MapPlan", "RoomName", "MascotConfig", "Machines/Machine", "Machines/Figure", "Machines/EggFigure", "Machines/SpiderFigure")]:
        with open(os.path.join(SRC, path)) as f:
            found[path] = f.read()
    return found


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
                          "artist": item["artist"], "aspect": size[0] / size[1], "picture": int(item["assetId"] or 0)})
    write_artworks(found)
    return found


def write_artworks(found):
    """The same list for the game, so that both hang the same paintings."""
    def text(value):
        return json.dumps(value, ensure_ascii=False)
    rows = "".join(f'\t{{ id = {text(a["id"])}, set = {text(a["set"])}, title = {text(a["title"])}, '
                   f'artist = {text(a["artist"])}, aspect = {a["aspect"]!r}, picture = {a["picture"]} }},\n' for a in found)
    lua = f"""--!strict
--[[
	Artworks: the paintings a museum may hang, in the art review's order.
	Written by the level viewer (tools/level-viewer/server.py) whenever it reads the
	review: don't edit it here. aspect: width by height. picture: its image on
	Roblox, or 0 for one that isn't there yet; it hangs as a blank canvas.
]]

export type Artwork = {{ id: string, set: string, title: string, artist: string, aspect: number, picture: number }}

-- stylua: ignore
return {{
{rows}}} :: {{ Artwork }}
"""
    with open(ARTWORKS, "a+", encoding="utf-8") as f:
        f.seek(0)
        if f.read() != lua:
            f.truncate(0)
            f.write(lua)


# ---------------------------------------------------------------- Edits to the Lua text
NAME = re.compile(r"[A-Za-z][A-Za-z0-9_]*")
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


def read_floors(lua):
    block = re.search(r"^Layout\.Floors = \{.*?^\}", lua, re.M | re.S)
    return {name: int(y) for name, y in re.findall(r"^\t(\w+) = (-?\d+),", block[0], re.M)} if block else {}


def write_floors(lua, floors):
    lua = re.sub(r"^Layout\.Floors = \{.*?^\}\n", "", lua, flags=re.M | re.S)
    lines = "".join(f"\t{named(name)} = {int(y)},\n" for name, y in sorted(floors.items()) if y)
    block = "Layout.Floors = { -- studs: rooms not at 0 (Museum/Heights.lua puts the stairs between)\n" + lines + "}\n"
    return re.sub(r"^((?:local Layout = \{\}\n)(?:\n?Layout\.(?:Seed|Rooms) = .*\n)*)", lambda m: m[1] + (block if lines else ""), lua, count=1, flags=re.M)


def named(name):
    if not NAME.fullmatch(name):
        raise ValueError(f"{name} can't be a space's name.")
    return name


def write_plan(game, plan):
    """The game's GridLayout.lua text with another plan in it (Plan.lua's, from the page)."""
    color = {}
    for line in game.splitlines():
        if line.startswith("\troom(") and "Color3" in line:
            color[line.split('"')[1]] = line[line.index("Color3"):line.rindex(")")]
    box = lambda s: ", ".join(str(int(s[k])) for k in ("x0", "x1", "z0", "z1"))
    spaces = []
    for s in plan["Spaces"]:
        name = named(s["name"])
        if "circle" in s:
            c = s["circle"]
            spaces.append(f'''\t{{
		name = "{name}",
		kind = "Room",
		x0 = {int(s["x0"])},
		x1 = {int(s["x1"])},
		z0 = {int(s["z0"])},
		z1 = {int(s["z1"])},
		height = {int(s["height"])},
		color = Color3.fromRGB(46, 44, 50),
		circle = {{ cx = {int(c["cx"])}, cz = {int(c["cz"])}, radius = {int(c["radius"])} }},
		inside = "{named(s["inside"])}",
	}},''')
        elif s["kind"] == "Room":
            spaces.append(f'\troom("{name}", {box(s)}, {int(s["height"])}{", " + color[name] if name in color else ""}),')
        else:
            spaces.append(f'\tcorridor("{name}", {box(s)}),')
    links = []
    for link in plan["Links"]:
        more = [str(int(link[k])) for k in ("width", "height") if link.get(k) is not None]
        if link.get("side"):
            more.append(f'"{named(link["side"])}"')
        links.append("\tlink(" + ", ".join([f'"{named(link[k])}"' for k in "ab"] + more) + "),")
    cuts = "".join(f'\tcut("{named(c["name"])}", {box(c)}),\n' for c in plan["Cuts"])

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
''' + cuts + "}\n\n"
    lua = lua.replace("local function link(", helper + "local function link(", 1)
    head = f"local Layout = {{}}\n\nLayout.Seed = {int(plan['Seed'])} -- generated by tools/level-viewer\nLayout.Rooms = {int(plan['Rooms'])} -- how many it was asked for\n"
    return write_floors(lua.replace("local Layout = {}\n", head, 1), plan.get("Floors") or {})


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
    if not NAME.fullmatch(name):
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
        floors, joined, todo = read_floors(lua), set(), [name]
        while todo:  # rooms with a door straight between them share a level
            n = todo.pop()
            joined.add(n)
            for m in LINK.finditer(lua):
                if n in (m[1], m[2]):
                    other = m[2] if n == m[1] else m[1]
                    if other not in joined and not re.search(rf'^\tcorridor\("{other}",', lua, re.M):
                        todo.append(other)
        for n in joined:
            floors[n] = round(int(op["floor"]) / STEP) * STEP
        return write_floors(lua, floors)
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
    elif op["op"] == "generate":
        after = write_plan(read_game(), op["plan"])
    elif op["op"] == "floors":  # new heights for the level as it is
        after = write_floors(before or read_game(), op["floors"])
    else:
        after = edit(before or read_game(), op)
    write_draft(after)
    undo.append(before)
    return layout()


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
        elif (m := MONSTER.fullmatch(self.path)) and os.path.isfile(os.path.join(SRC, m[1])):
            with open(os.path.join(SRC, m[1]), "rb") as f:
                self.reply(200, f.read(), "text/plain; charset=utf-8")
        elif (m := PARTICLES.fullmatch(self.path)) and os.path.isfile(os.path.join(STUDIO, m[1])):
            with open(os.path.join(STUDIO, m[1]), "rb") as f:
                self.reply(200, f.read(), "application/octet-stream")
        elif self.path == "/layout.json":
            self.run(layout)
        elif self.path == "/generator.json":
            self.run(generator)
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
