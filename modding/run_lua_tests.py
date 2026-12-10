"""Run local Lua tests with the game's own LuaJIT DLL (no third-party runtime)."""

from __future__ import annotations

import argparse
import ctypes
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent


def extract_file(target: Path, data: bytes) -> None:
    """Keep concurrent test readers on complete, immutable bytecode files."""
    if target.exists() and target.read_bytes() == data:
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as stream:
        temporary = Path(stream.name)
        stream.write(data)
    try:
        temporary.replace(target)
    finally:
        temporary.unlink(missing_ok=True)


def prepare_runtime(game: Path) -> None:
    os.chdir(ROOT)
    runtime = ROOT / "modding" / "scratch" / "runtime"
    # 1.02.x and 2.x store resources beside the launcher; 1.01.x embeds them in the EXE.
    archive_path = game / "main.kra"
    if not archive_path.is_file():
        archive_path = game / "Kingdom Rush Genesis.exe"
    with zipfile.ZipFile(archive_path) as archive:
        extract_file(runtime / "version.lua", archive.read("version.lua"))
        for name in ("all/constants.lua", "all/utils.lua", "all/script_utils.lua", "all/path_db.lua",
                     "kr6/scripts_game.lua", "kr6/data/balance/balance.lua", "sequels/game_gui.lua"):
            extract_file(ROOT / "modding" / "originals" / name, archive.read(name))
        for name in archive.namelist():
            if name.startswith(("lib/klua/", "lib/hump/")) and name.endswith(".lua"):
                target = runtime / name
                extract_file(target, archive.read(name))
        extract_file(runtime / "ui" / "map_data.lua", archive.read("kr6-desktop/data/map_data.lua"))
        extract_file(runtime / "ui" / "room_tower.lua", archive.read("_assets/kr6-desktop/images/ipad/room_tower.lua"))
        for name in ("lib/klove/animation_db.lua", "kr6/data/exoskeletons/go_hero_bolin/bolinDef.exo3"):
            extract_file(runtime / "bolin" / Path(name).name, archive.read(name))
        name = "kr6/data/exoskeletons/go_hero_osnir/hero_osnir_unitDef.exo3"
        if name in archive.namelist():
            extract_file(runtime / "osnir" / "hero_osnir_unitDef.exo3", archive.read(name))
            for member in ("all/sound_db.lua", "_assets/kr6-desktop/sounds/sounds.lua"):
                extract_file(runtime / "osnir" / Path(member).name, archive.read(member))
        faustus = "kr6/data/exoskeletons/go_hero_faustus/hero_faustusDef.exo3"
        if faustus in archive.namelist():
            extract_file(runtime / "faustus" / Path(faustus).name, archive.read(faustus))
        for stem in ("hero_illiana_dragonDef", "hero_illianaDef", "hero_illiana_walk2Def"):
            name = f"kr6/data/exoskeletons/go_hero_illiana/{stem}.exo3"
            extract_file(runtime / "illiana" / Path(name).name, archive.read(name))
        for level in (7, 14, 15, 18):
            for kind in ("paths", "grid", "data"):
                name = f"level{level:02d}_{kind}.lua"
                extract_file(runtime / "maps" / name, archive.read(f"kr6/data/levels/{name}"))
        for level in range(19, 25):
            if f"kr6/data/levels/level{level}_paths.lua" not in archive.namelist():
                continue  # Older builds contain fewer side campaigns.
            for kind in ("paths", "grid", "data"):
                name = f"level{level}_{kind}.lua"
                extract_file(runtime / "maps" / name, archive.read(f"kr6/data/levels/{name}"))
        for name in ("level21_grid_wave6.lua", "level21_grid_wave_boss.lua"):
            member = f"kr6/data/levels/{name}"
            if member in archive.namelist():
                extract_file(runtime / "maps" / name, archive.read(member))
        name = "level18_fase_2_grid.lua"
        member = f"kr6/data/levels/{name}"
        if member in archive.namelist():
            extract_file(runtime / "maps" / name, archive.read(member))


def run_test(game: Path, test: Path) -> int:
    dll = ctypes.CDLL(str(game / "lua51.dll"))
    dll.luaL_newstate.restype = ctypes.c_void_p
    for name in ("luaL_openlibs", "lua_close"):
        getattr(dll, name).argtypes = [ctypes.c_void_p]
    dll.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
    dll.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
    dll.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    dll.lua_tolstring.restype = ctypes.c_char_p
    state = dll.luaL_newstate()
    dll.luaL_openlibs(state)
    try:
        source = test.read_text(encoding="utf-8").encode("utf-8")
        result = dll.luaL_loadbuffer(state, source, len(source), b"@patrol-tests")
        if not result:
            result = dll.lua_pcall(state, 0, 0, 0)
        if result:
            print(dll.lua_tolstring(state, -1, None).decode("utf-8", errors="replace"))
            return 1
        return 0
    finally:
        dll.lua_close(state)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("test", nargs="?", default="modding/tests/patrol.lua")
    parser.add_argument("--game-dir", type=Path, default=ROOT,
                        help="Installed game directory containing the EXE and lua51.dll")
    parser.add_argument("--all", action="store_true", help="Run all tests in separate processes")
    args = parser.parse_args()
    game = args.game_dir.resolve()
    if not (game / "Kingdom Rush Genesis.exe").is_file() or not (game / "lua51.dll").is_file():
        parser.error("--game-dir must point to an installed Windows copy of Kingdom Rush Genesis")
    prepare_runtime(game)
    if not args.all:
        return run_test(game, Path(args.test))
    tests = sorted(p for p in (ROOT / "modding/tests").glob("*.lua") if not p.stem.endswith("harness"))
    failed, logs = [], []
    for test in tests:
        result = subprocess.run([sys.executable, "-X", "utf8", str(Path(__file__).resolve()),
                                 str(test), "--game-dir", str(game)], cwd=ROOT,
                                capture_output=True, text=True, encoding="utf-8")
        logs.append(f"=== {test.name}: {result.returncode} ===\n{result.stdout}{result.stderr}")
        print(f"{'PASS' if result.returncode == 0 else 'FAIL'} {test.name}", flush=True)
        if result.returncode:
            failed.append(test.name)
            print(result.stdout + result.stderr, flush=True)
    (ROOT / "modding/scratch/test-results.log").write_text("\n".join(logs), encoding="utf-8")
    print(f"RESULT {len(tests) - len(failed)}/{len(tests)} passed; failures: {failed}")
    return int(bool(failed))


if __name__ == "__main__":
    raise SystemExit(main())
