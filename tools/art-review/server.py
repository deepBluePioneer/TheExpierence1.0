"""Art review: a small local web app that shows every art image we have, so the user can
mark by hand which ones to hang and which to upload.

Run from the repo root:  python3 -I tools/art-review/server.py   then open http://127.0.0.1:8765

Images come from:
  - assets/art/review/batches.csv   the new art (uploaded to StarFissure12, waiting, or rejected)
  - src/ServerStorage/Level/ArtCatalog.lua + assets/art/raw, by-room   the art already in the game
Choices are saved to assets/art/review/decisions.csv (one row per image), nothing else is changed.
Serves on 127.0.0.1 only.
"""
import csv, json, os, re, unicodedata, urllib.parse
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ART = os.path.join(ROOT, "assets", "art")
REVIEW = os.path.join(ART, "review")
DECISIONS = os.path.join(REVIEW, "decisions.csv")
FIELDS = ["Id", "Name", "Room", "Status", "AssetId", "Hang", "Upload", "Note", "Reviewed"]
HERE = os.path.dirname(os.path.abspath(__file__))


def norm(s):
    s = unicodedata.normalize("NFKD", str(s or "")).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]", "", s)


def read_csv(path):
    return list(csv.DictReader(open(path))) if os.path.exists(path) else []


def new_art():
    names = {r["File"]: r for r in read_csv(os.path.join(ART, "file-names.csv"))}
    uploads = {}
    for line in open(os.path.join(REVIEW, "uploads.jsonl")):
        d = json.loads(line)
        if "assetId" in d:
            uploads[d["file"]] = d
    items = []
    for r in read_csv(os.path.join(REVIEW, "batches.csv")):
        up = uploads.get(r["UploadFile"], {})
        screen = r["Painting"]
        if screen.startswith("rejected"):
            status = "rejected"
        elif r["Uploaded"] == "yes":
            status = "uploaded"
        else:
            status = "waiting"
        n = names.get(r["Path"], {})
        mod = up.get("moderationState", "")
        if "DBDC017C" in r["UploadFile"] or "E830AD24" in r["UploadFile"]:
            mod = "Rejected"
        if "D6D164C7" in r["UploadFile"]:
            up = {}  # Roblox won't show it ("not approved"): it hangs as a blank canvas
        items.append(dict(
            id=os.path.basename(r["UploadFile"]),
            name=r["RobloxName"],
            room=r["Room"], set=r["Set"], status=status,
            assetId=up.get("assetId", ""), moderation=mod,
            title=n.get("Title", ""), artist=n.get("Artist", ""),
            screen="" if screen == "yes" else ("screen: not a painting, poster or print" if screen == "no" else screen),
            image=r["UploadFile"],
            planHang=status != "rejected" and screen == "yes",
            planUpload=status == "waiting" and screen == "yes",
        ))
    return items


def old_catalogue():
    files = []
    for base in ("raw", "by-room"):
        for dp, _, fs in os.walk(os.path.join(ART, base)):
            files += [os.path.join(dp, f) for f in fs if f.lower().endswith((".jpg", ".jpeg", ".png"))]
    keyed = [(norm(os.path.splitext(os.path.basename(f))[0]), f) for f in files]
    items, cur = [], None
    for line in open(os.path.join(ROOT, "src", "ServerStorage", "Level", "ArtCatalog.lua")):
        m = re.match(r"\t(\w+) = table\.freeze\(\{", line)
        if m:
            cur = m.group(1)
        m = re.search(r'Id = (\d+), Title = "((?:[^"\\]|\\.)*)", Artist = "((?:[^"\\]|\\.)*)"', line)
        if not m:
            continue
        aid, title, artist = m.groups()
        t, surname = norm(title), norm(artist.split()[-1] if artist.split() else "")
        # whole title first (Bayeux panel 1 vs 2); a short title ("Scenes") must also match the artist
        img = next((f for k, f in keyed if t and t in k and (len(t) >= 10 or (surname and surname in k))), "")
        for k, f in ([] if img else keyed):  # raw files are "<Surname>_<TitleWords>"
            if t[:14] and t[:14] in k and (not surname or surname in k or len(t) > 20):
                img = f
                break
        if not img:
            for k, f in keyed:
                if t[:10] and t[:10] in k:
                    img = f
                    break
        items.append(dict(
            id="catalogue-" + aid, name=title, room="", set=cur, status="in game (old account)",
            assetId=aid, moderation="", title=title, artist=artist, screen="",
            image=os.path.relpath(img, ROOT) if img else "", planHang=True, planUpload=False,
        ))
    return items


def load_items():
    items = new_art() + old_catalogue()
    saved = {r["Id"]: r for r in read_csv(DECISIONS)}
    for it in items:
        s = saved.get(it["id"])
        it["hang"] = (s["Hang"] == "yes") if s else it["planHang"]
        it["upload"] = (s["Upload"] == "yes") if s else it["planUpload"]
        it["note"] = s["Note"] if s else ""
        it["reviewed"] = s["Reviewed"] if s else ""
    return items


ITEMS = load_items()
BY_ID = {it["id"]: it for it in ITEMS}


def save():
    with open(DECISIONS, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=FIELDS)
        w.writeheader()
        for it in ITEMS:
            if it["reviewed"]:
                w.writerow(dict(Id=it["id"], Name=it["name"], Room=it["room"], Status=it["status"], AssetId=it["assetId"],
                                Hang="yes" if it["hang"] else "no", Upload="yes" if it["upload"] else "no",
                                Note=it["note"], Reviewed=it["reviewed"]))


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store" if ctype == "application/json" else "max-age=3600")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/":
            return self.send(200, open(os.path.join(HERE, "index.html"), "rb").read(), "text/html; charset=utf-8")
        if path == "/api/items":
            return self.send(200, json.dumps(ITEMS))
        if path.startswith("/img/"):
            it = BY_ID.get(urllib.parse.unquote(path[5:]))
            if not it or not it["image"]:
                return self.send(404, "no image", "text/plain")
            full = os.path.realpath(os.path.join(ROOT, it["image"]))
            if not full.startswith(os.path.realpath(ART) + os.sep) or not os.path.isfile(full):
                return self.send(404, "no image", "text/plain")
            ctype = "image/png" if full.lower().endswith(".png") else "image/jpeg"
            return self.send(200, open(full, "rb").read(), ctype)
        self.send(404, "not found", "text/plain")

    def do_POST(self):
        if urllib.parse.urlparse(self.path).path != "/api/mark":
            return self.send(404, "not found", "text/plain")
        try:
            d = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        except ValueError:
            return self.send(400, '{"error":"bad json"}')
        it = BY_ID.get(d.get("id"))
        if not it:
            return self.send(404, '{"error":"unknown id"}')
        for k in ("hang", "upload"):
            if isinstance(d.get(k), bool):
                it[k] = d[k]
        if isinstance(d.get("note"), str):
            it["note"] = d["note"][:200]
        if it["status"] == "rejected":
            it["upload"] = it["hang"] = False  # Roblox rejected it: never again
        it["reviewed"] = datetime.now().isoformat(timespec="seconds")
        save()
        self.send(200, json.dumps(it))


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8765"))
    print(f"Art review: {len(ITEMS)} images, http://127.0.0.1:{port}")
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
