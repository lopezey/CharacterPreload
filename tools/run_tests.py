"""Run the Character Preload tests with the game's own engine (Godot 3.5.1).

The game's files can't live in this repo, so this builds a sandbox from your
own install in your temp folder (%TEMP%\CharPreloadSandbox, a short path:
the game's engine can't open paths over Windows' 260-character limit, and the
extracted game has deep ones). It extracts the game's .pck,
stubs out the game's autoloads (so nothing boots, connects to Steam or touches
your saves), copies in this mod and the tests, and runs each suite headless.

Usage:
    python tools/run_tests.py [game folder]

The game folder defaults to the usual Steam locations. If YourOnlySelect.zip is
in the game's mods folder, or Character Codex is in your Workshop folder, they
are added too, to check that the mods still chain-extend character select.
"""
import glob, os, shutil, struct, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MOD = "_CharPreload"
SANDBOX = os.path.join(tempfile.gettempdir(), "CharPreloadSandbox")
PROJECT = os.path.join(SANDBOX, "project")
SUITES = [("_check", "CHECK RESULT"), ("_test", "TEST RESULT"),
          ("_test_clean", "CLEAN RESULT"), ("_test_budget", "TEST RESULT")]
AUTOLOADS = ["Steam", "Global", "FileManager", "SteamHustle", "ReplayManager", "Network", "ModIO",
             "ModLoader", "SteamLobby", "Custom", "Hotkeys", "ModOverride", "BorderManager",
             "UIManager", "ModIOAuth", "RenderCompat"]
USER_DIR_NAME = "CharPreloadCheck" # separate from the game's own user folder


def find_game():
    if len(sys.argv) > 1:
        return sys.argv[1]
    for base in [r"C:\Program Files (x86)\Steam", r"D:\SteamLibrary", r"E:\SteamLibrary", r"D:\Steam", r"E:\Steam"]:
        path = os.path.join(base, "steamapps", "common", "YourOnlyMoveIsHUSTLE")
        if os.path.isfile(os.path.join(path, "YourOnlyMoveIsHUSTLE.pck")):
            return path
    sys.exit("Game folder not found: pass it as the first argument.")


def extract_pck(pck, out):
    with open(pck, "rb") as f:
        assert f.read(4) == b"GDPC", "not a Godot pack"
        f.read(16 + 64)
        entries = []
        for _ in range(struct.unpack("<I", f.read(4))[0]):
            name = f.read(struct.unpack("<I", f.read(4))[0]).rstrip(b"\0").decode()
            offset, size = struct.unpack("<QQ", f.read(16))
            f.read(16)
            entries.append((name, offset, size))
        for name, offset, size in entries:
            dest = os.path.join(out, name.replace("res://", ""))
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            f.seek(offset)
            with open(dest, "wb") as d:
                d.write(f.read(size))
    return len(entries)


def copy_mod_folder(zip_path, folder):
    with zipfile.ZipFile(zip_path) as z:
        for name in z.namelist():
            if name.startswith(folder + "/") and not name.endswith("/"):
                dest = os.path.join(PROJECT, name)
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                with open(dest, "wb") as d:
                    d.write(z.read(name))
    print("  with", folder, "from", os.path.basename(zip_path))


def build_sandbox(game):
    pck = os.path.join(game, "YourOnlyMoveIsHUSTLE.pck")
    stamp = os.path.join(SANDBOX, "pck_mtime.txt")
    fresh = os.path.isfile(stamp) and open(stamp).read() == str(os.path.getmtime(pck))
    if not fresh:
        shutil.rmtree(SANDBOX, ignore_errors=True)
        os.makedirs(PROJECT)
        print("extracting game data:", extract_pck(pck, PROJECT), "files")
        # the exe gets another name so it doesn't pick up the game's .pck next to it
        shutil.copy2(os.path.join(game, "YourOnlyMoveIsHUSTLE.exe"), os.path.join(SANDBOX, "checker.exe"))
        for dll in glob.glob(os.path.join(game, "*.dll")):
            shutil.copy2(dll, SANDBOX)
        open(stamp, "w").write(str(os.path.getmtime(pck)))
    os.makedirs(os.path.join(PROJECT, "_stub"), exist_ok=True)
    open(os.path.join(PROJECT, "_stub", "Stub.gd"), "w").write("extends Node\n")
    with open(os.path.join(PROJECT, "override.cfg"), "w") as f:
        f.write('[application]\nconfig/name="%s"\nconfig/use_custom_user_dir=false\nrun/main_scene=""\n' % USER_DIR_NAME)
        f.write("[autoload]\n")
        for name in AUTOLOADS:
            f.write('%s="%sres://_stub/Stub.gd"\n' % (name, "" if name == "Steam" else "*"))
    for folder in [MOD, "YourOnlySelect", "_tri_char_codex"]:
        shutil.rmtree(os.path.join(PROJECT, folder), ignore_errors=True)
    shutil.copytree(os.path.join(ROOT, MOD), os.path.join(PROJECT, MOD))
    yos = os.path.join(game, "mods", "YourOnlySelect.zip")
    if os.path.isfile(yos):
        copy_mod_folder(yos, "YourOnlySelect")
    workshop = os.path.join(os.path.dirname(os.path.dirname(game)), "workshop", "content", "2212330")
    codex = glob.glob(os.path.join(workshop, "*", "_tri_char_codex.zip"))
    if codex:
        copy_mod_folder(codex[0], "_tri_char_codex")
    for test in glob.glob(os.path.join(ROOT, "tests", "*.gd")):
        shutil.copy2(test, PROJECT)


def main():
    game = find_game()
    build_sandbox(game)
    failed = []
    for suite, marker in SUITES:
        try:
            out = subprocess.run([os.path.join(SANDBOX, "checker.exe"), "--no-window", "--path", PROJECT,
                                  "-s", "res://%s.gd" % suite], capture_output=True, text=True,
                                 errors="replace", timeout=120).stdout
        except subprocess.TimeoutExpired:
            out = ""
        lines = [l for l in out.splitlines() if l.startswith(("  ok", "  FAIL", "CHECK", "CharPreload:"))
                 or marker in l or "SCRIPT ERROR" in l]
        result = [l for l in lines if marker in l]
        passed = bool(result) and "PASS" in result[-1] and not any("SCRIPT ERROR" in l for l in lines)
        print("\n== %s: %s" % (suite, "PASS" if passed else "FAIL"))
        for l in lines:
            print("  " + l)
        if not passed:
            failed.append(suite)
    user_dir = os.path.join(os.environ.get("APPDATA", ""), "Godot", "app_userdata", USER_DIR_NAME)
    shutil.rmtree(user_dir, ignore_errors=True)
    print("\nALL PASS" if not failed else "\nFAILED: " + ", ".join(failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
