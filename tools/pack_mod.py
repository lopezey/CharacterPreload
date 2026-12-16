"""Build _CharPreload.zip from the _CharPreload/ folder.

Usage:
    python tools/pack_mod.py                 # just build the zip
    python tools/pack_mod.py <mods folder>   # build it and copy it into the game's mods folder
"""
import os, shutil, sys, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
NAME = "_CharPreload"

src = os.path.join(ROOT, NAME)
out = os.path.join(ROOT, NAME + ".zip")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr(NAME + "/", "")
    for f in sorted(os.listdir(src)):
        z.write(os.path.join(src, f), NAME + "/" + f)
print(zipfile.ZipFile(out).namelist())
print("built", out)

if len(sys.argv) > 1:
    dest = os.path.join(sys.argv[1], NAME + ".zip")
    shutil.copy2(out, dest)
    print("copied to", dest)
