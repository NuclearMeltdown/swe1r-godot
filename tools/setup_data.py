"""Builds game/data from an installed copy of the original PC game (STAR WARS Episode I Racer).
Nothing from the original ships with this project; every model, texture, track, text and table
the game loads is converted here from the user's own installation (Steam, GOG, or CD) and stays
on this machine.

Usage: venv/Scripts/python -I setup_data.py "<game folder>" [--only=step,step]
The game folder is the one holding SWEP1RCR.EXE (or mrgamefixer_data/bin/SWEP1RCR.EXE) and data/.
EOR_DATA overrides the output folder (default game/data).
Steps: tables texts fonts sprites slots tracks models ui images sounds.
"""
import argparse, json, os, pathlib, shutil, subprocess, sys

TOOLS = pathlib.Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402

DATA = pathlib.Path(os.environ.get("EOR_DATA") or TOOLS.parent / "game" / "data")
POD_MODELS = [2, 4, 6, 8, 9, 12, 14, 17, 16, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46]
PILOT_MODELS = [87, 86, 91, 93, 105, 89, 96, 99, 92, 95, 98, 88, 97, 100, 103, 106, 107, 90, 102, 94, 104, 101, 108]
SECRET_PODS = [299, 301]
PROPS = [*range(0, 47), 48, 49, *range(50, 55), 70, 71, *range(76, 111), 114, *range(116, 121), 121, 122, *range(123, 128), 146, 147, 154, 155,
         *range(157, 196), 196, 197, *range(198, 207), 230, 234, 235, 236, *range(237, 255),
         279, 280, *range(295, 302), 304, 305, *range(306, 313), 314, 317, 318, 319, 321]
UI_ROOT = "411950"
STEPS = ["tables", "texts", "fonts", "sprites", "slots", "tracks", "models", "ui", "images", "sounds"]


def fail(msg: str):
    print("ERROR:", msg)
    sys.exit(1)


def run(script: str, *args):
    print(">", script, *[a if len(a) < 60 else a[:57] + "..." for a in map(str, args)], flush=True)
    env = dict(os.environ, EOR_DATA=str(DATA))
    r = subprocess.run([sys.executable, "-I", str(TOOLS / script), *map(str, args)], cwd=TOOLS, env=env,
                       stdin=subprocess.DEVNULL)
    if r.returncode:
        fail("%s failed (code %d)" % (script, r.returncode))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    if len(args) != 1:
        fail(__doc__.strip())

    resolved = exe_compat.resolve_source(pathlib.Path(args[0]))
    if not resolved["assets_ready"]:
        fail("Original installation incomplete: " + ", ".join(resolved["missing"]))
    if not resolved["supported"]:
        fail("Unsupported SWEP1RCR.EXE (sha1 %s); Steam and GOG PC builds are supported." % resolved["sha1"])

    game = pathlib.Path(resolved["path"])
    exe = pathlib.Path(resolved["exe"])
    sha = resolved["sha1"]

    steps = opts["only"].split(",") if "only" in opts else STEPS
    for s in steps:
        if s not in STEPS:
            fail("Unknown step " + s)

    DATA.mkdir(parents=True, exist_ok=True)
    build = TOOLS / "build"
    build.mkdir(exist_ok=True)

    if "tables" in steps:
        for script in ["extract_hangar.py", "extract_poddata.py", "extract_upgrades.py", "extract_racers.py"]:
            run(script, exe)
    if "texts" in steps:
        run("import_texts.py", exe)
        run("extract_taunts.py", exe, DATA / "texts.json")
        # Optional local translation packs (mod folder or localized retail data/racer.tab).
        german = pathlib.Path(opts["locale-de"]) if "locale-de" in opts else exe_compat.child_icase(
            exe_compat.child_icase(exe_compat.child_icase(game, "mrgamefixer_data"), "bin"), "data"
        )
        german_tab = exe_compat.child_icase(german, "racer.tab") if german.is_dir() else german
        if german_tab.is_file():
            run("import_texts.py", exe, "--tab=" + str(german_tab), "--locale=de")
        data_tab = exe_compat.child_icase(exe_compat.child_icase(game, "data"), "racer.tab")
        if data_tab.is_file():
            import import_texts  # noqa: E402
            detected = import_texts.detect_tab_locale(import_texts.read_tab(data_tab.read_bytes()))
            if detected and detected != "en":
                run("import_texts.py", exe, "--tab=" + str(data_tab), "--locale=" + detected)
        run("import_de_taunts.py")
    if "fonts" in steps:
        run("import_fonts.py", exe)
    if "sprites" in steps:
        run("import_sprites.py", game)
    if "slots" in steps:
        run("sprite_slots.py", exe, DATA / "sprite_slots.json")
    if "tracks" in steps:
        run("import_track.py", game, "all")
    if "models" in steps:
        run("display_pod.py", game, build / "display_pod.json", *POD_MODELS, *SECRET_PODS)
        shutil.copy2(build / "display_scene.json", DATA / "display_scene.json")
        run("import_model.py", game, "--display", build / "display_pod.json", "pods", "pilots", *SECRET_PODS)
        run("import_model.py", game, *[m for m in PROPS if m not in POD_MODELS + PILOT_MODELS + SECRET_PODS])
    if "ui" in steps:
        run("ui_native.py", exe, DATA / "ui_pc.json", UI_ROOT)
    if "images" in steps:
        run("extract_icon.py", exe)
        dst = DATA / "ui_images"
        dst.mkdir(exist_ok=True)
        img_src = exe_compat.child_icase(exe_compat.child_icase(game, "data"), "images")
        for f in img_src.iterdir():
            if f.is_file():
                shutil.copy2(f, dst / f.name)
    if "sounds" in steps:
        run("import_sounds.py", game)
        run("extract_ambient.py", exe)
    for sub in ("fonts", "models", "sounds", "textures", "tracks", "ui_images"):
        sub_dir = DATA / sub
        if sub_dir.is_dir():
            (sub_dir / ".gdignore").touch()
    (DATA / "setup.json").write_text(
        json.dumps({"exe_sha1": sha, "edition": resolved["edition"], "version": 1}) + "\n",
        encoding="utf-8",
    )
    print("done:", DATA, f"({resolved['edition']})")


if __name__ == "__main__":
    main()
