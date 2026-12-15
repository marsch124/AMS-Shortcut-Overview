#!/usr/bin/env python3
"""Makes the pictures of Settings > How it works (0.9.7).

The app draws its real screens in picture mode (`--snapshots`, only on a TEST list) with an INVENTED list that
this script writes (ready-made apps from Starter.json, invented learned dates, an invented top panel; never his
real list). The script cuts the parts the guide shows out of those pictures, by day and by night, and puts them in
App/Resources/Guide. Run it after a change to a screen, then `xcodegen generate`:

    python3 Tools/guide-pictures.py ["path/to/AMS Shortcut Overview.app"]
    python3 Tools/guide-pictures.py --raw <folder>     # only draw the whole screens into a folder, to look at them
    python3 Tools/guide-pictures.py --sheet <folder>   # contact sheet with the numbered circles drawn on (day + night)

The copy that draws is started with its own settings (command line), so his switches are never touched.
"""
import datetime, json, os, re, subprocess, sys, tempfile, uuid
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
OUT = os.path.join(ROOT, "App", "Resources", "Guide")
GUIDE = os.path.join(ROOT, "App", "Sources", "Guide.swift")
APP = os.path.join(ROOT, "build", "Build", "Products", "Release", "AMS Shortcut Overview.app")
# 3 pixels a point, so the bigger view (1.5 times) stays sharp. GuidePicture.pixelsPerPoint must match.
S = 3

# name in the guide: (picture of the picture mode, cut-out in points: left, top, right, bottom or None for all)
PARTS = {
    "cards":     ("cards", (-14, 158, 272, 314)),            # the first card, a little room round it for the circles
    "quiz":      ("quiz-cards", (-14, 158, 272, 314)),
    "today":     ("today-cards", (-14, 186, 272, 340)),
    "panel":     ("toppanel", (-14, -14, 474, 144)),
    "window":    ("page-shortcuts", (0, 0, 700, 330)),
    "addbar":    ("page-shortcuts", (0, 468, 714, 520)),
    "editor":    ("editor", (-14, 0, 440, 208)),
    "panelpage": ("page-toppanel", None),
    "learned":   ("page-learned", (0, 0, 700, 290)),
    "removed":   ("page-removed", (0, 0, 700, 290)),
    "settings":  ("page-settings", (0, 40, 700, 440)),
}

def fixture(folder):
    """An invented list: 5 ready-made apps, some learned, one recheck, one removed shortcut, one removed app, a panel."""
    starter = json.load(open(os.path.join(ROOT, "App", "Resources", "Starter.json")))
    by = {g["name"]: g for g in starter["groups"]}
    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
    iso = lambda d: d.strftime("%Y-%m-%dT%H:%M:%SZ")
    def mk(name):
        g = json.loads(json.dumps(by[name]))
        g["id"] = str(uuid.uuid4())
        for s in g["shortcuts"]:
            s["id"] = str(uuid.uuid4()); s["addedAt"] = iso(now - datetime.timedelta(days=60)); s["recheckDone"] = False
        return g
    groups = [mk(n) for n in ("Obsidian", "Raycast", "Fusion", "Finder", "Xcode", "Safari")]
    obs, ray, fus, fin, xc, saf = groups
    d = lambda **k: iso(now - datetime.timedelta(**k))
    obs["shortcuts"][1]["learnedAt"] = d(hours=3)
    obs["shortcuts"][5]["learnedAt"] = d(days=20)          # more than 14 days: comes back once ("Still know it?")
    obs["shortcuts"][6]["learnedAt"] = d(days=40); obs["shortcuts"][6]["recheckDone"] = True
    ray["shortcuts"][1]["learnedAt"] = d(days=2)
    fus["shortcuts"][0]["learnedAt"] = d(days=16)
    fin["shortcuts"][2]["learnedAt"] = d(days=5)
    fin["shortcuts"][3]["removedAt"] = d(days=1)
    saf["removedAt"] = d(days=3)
    panel = {"headings": [
        {"id": str(uuid.uuid4()), "name": "Writing", "colour": "purple",
         "picks": [obs["shortcuts"][0]["id"], obs["shortcuts"][2]["id"], ray["shortcuts"][0]["id"]]},
        {"id": str(uuid.uuid4()), "name": "Building", "colour": "blue",
         "picks": [xc["shortcuts"][0]["id"], fin["shortcuts"][0]["id"], fus["shortcuts"][4]["id"]]},
    ], "left": 0, "top": 0, "width": 460}
    os.makedirs(folder, exist_ok=True)
    json.dump({"version": 1, "groups": groups, "panel": panel}, open(os.path.join(folder, "shortcuts.json"), "w"), indent=1)

def run_app(app, shots, extra, prefix="", only=None):
    exe = os.path.join(app, "Contents", "MacOS", "AMS Shortcut Overview")
    list_folder = tempfile.mkdtemp(prefix="shortcuts-list-")
    fixture(list_folder)
    cmd = [exe, "--snapshots", shots, "--scale", str(S)] + (["--prefix", prefix] if prefix else []) + (["--only", only] if only else []) + extra
    subprocess.run(cmd, check=True, timeout=240, env=dict(os.environ, AMS_SHORTCUTS_FOLDER=list_folder))

def draw_all(app, raw):
    base = ["-look", "system", "-showCards", "YES", "-showPanel", "YES", "-rowsPerCard", "5"]
    run_app(app, raw, base + ["-quiz", "NO", "-dailyPick", "NO"])
    run_app(app, raw, base + ["-quiz", "YES", "-dailyPick", "NO"], prefix="quiz-", only="cards")
    run_app(app, raw, base + ["-quiz", "NO", "-dailyPick", "YES"], prefix="today-", only="cards")

def make(raw):
    os.makedirs(OUT, exist_ok=True)
    for tag in ("day", "night"):
        for name, (source, box) in PARTS.items():
            image = Image.open(os.path.join(raw, f"{source}-{tag}.png")).convert("RGBA")
            if box: image = image.crop(tuple(S * v for v in box))
            bg = Image.new("RGBA", image.size, (236, 236, 236, 255) if tag == "day" else (38, 38, 38, 255))
            bg.alpha_composite(image)
            path = os.path.join(OUT, f"guide-{name}-{tag}.png")
            bg.convert("RGB").save(path, optimize=True)
            print(f"{os.path.basename(path)}  {bg.width // S} x {bg.height // S} points")

def marks_by_picture():
    """The numbered circles, read from Guide.swift: picture name -> [(n, x, y)]."""
    text = open(GUIDE).read()
    found = {}
    for m in re.finditer(r'picture: "([a-z]+)",\s*marks: \[(.*?)\],\s*lines:', text, re.S):
        found[m.group(1)] = [(int(a), float(b), float(c)) for a, b, c in re.findall(r'GuideMark\((\d+), ([\d.]+), ([\d.]+)\)', m.group(2))]
    return found

def sheet(folder):
    """One picture of every guide picture with its circles drawn on, day on the left, night on the right."""
    marks = marks_by_picture()
    font = ImageFont.load_default()
    for name in sorted(marks):
        pair = []
        for tag in ("day", "night"):
            image = Image.open(os.path.join(OUT, f"guide-{name}-{tag}.png")).convert("RGB")
            draw = ImageDraw.Draw(image)
            r = 8.5 * S
            for n, x, y in marks[name]:
                cx, cy = x * S, y * S
                fill, ink = ((255, 255, 255), (0, 0, 0)) if tag == "night" else ((30, 30, 30), (255, 255, 255))
                draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=fill, outline=ink)
                draw.text((cx - 3, cy - 5), str(n), fill=ink, font=font)
            pair.append(image)
        out = Image.new("RGB", (pair[0].width + pair[1].width + 30, pair[0].height), (128, 128, 128))
        out.paste(pair[0], (0, 0)); out.paste(pair[1], (pair[0].width + 30, 0))
        out.save(os.path.join(folder, f"sheet-{name}.png"))
        print(f"sheet-{name}.png")

def main():
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "--sheet":
        os.makedirs(args[1], exist_ok=True); return sheet(args[1])
    if len(args) >= 2 and args[0] == "--raw":
        os.makedirs(args[1], exist_ok=True); return draw_all(args[2] if len(args) > 2 else APP, args[1])
    app = args[0] if args else APP
    with tempfile.TemporaryDirectory() as raw:
        draw_all(app, raw)
        make(raw)

if __name__ == "__main__":
    main()
