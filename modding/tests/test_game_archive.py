"""Verify extraction from both shipped game resource layouts."""
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location("run_lua_tests", Path(__file__).parents[1] / "run_lua_tests.py")
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

class GameArchiveTests(unittest.TestCase):
    def setUp(self):
        self.previous_cwd = Path.cwd()
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.game = self.root / "game with spaces"
        self.game.mkdir()
        self.workspace = self.root / "workspace"
        self.workspace.mkdir()
        self.root_patch = patch.object(runner, "ROOT", self.workspace)
        self.root_patch.start()

    def tearDown(self):
        os.chdir(self.previous_cwd)
        self.root_patch.stop()
        self.temp.cleanup()

    def archive(self, path, marker, legacy=False):
        names = ["version.lua", "all/constants.lua", "all/utils.lua", "all/script_utils.lua", "all/path_db.lua",
                 "kr6/scripts_game.lua", "kr6/data/balance/balance.lua", "sequels/game_gui.lua",
                 "lib/klua/vector.lua", "lib/hump/signal.lua", "kr6-desktop/data/map_data.lua",
                 "_assets/kr6-desktop/images/ipad/room_tower.lua", "lib/klove/animation_db.lua",
                 "kr6/data/exoskeletons/go_hero_bolin/bolinDef.exo3"]
        names += [f"kr6/data/exoskeletons/go_hero_illiana/{name}.exo3" for name in
                  ("hero_illiana_dragonDef", "hero_illianaDef", "hero_illiana_walk2Def")]
        names += [f"kr6/data/levels/level{level:02d}_{kind}.lua" for level in (7,14,15,18)
                  for kind in ("paths", "grid", "data")]
        if legacy:
            names.append("kr6/data/levels/level18_fase_2_grid.lua")
        else:
            names += [f"kr6/data/levels/level{level}_{kind}.lua" for level in range(19, 25)
                      for kind in ("paths", "grid", "data")]
            names += ["kr6/data/levels/level21_grid_wave6.lua", "kr6/data/levels/level21_grid_wave_boss.lua"]
        with zipfile.ZipFile(path, "w") as archive:
            for name in names:
                archive.writestr(name, marker + name.encode())

    def test_legacy_fused_executable(self):
        target = self.game / "Kingdom Rush Genesis.exe"
        self.archive(target, b"legacy:", legacy=True)
        target.write_bytes(b"MZ-test-launcher" + target.read_bytes())
        runner.prepare_runtime(self.game)
        self.assertEqual((self.workspace / "modding/originals/all/constants.lua").read_bytes(),
                         b"legacy:all/constants.lua")
        self.assertTrue((self.workspace / "modding/scratch/runtime/maps/level18_fase_2_grid.lua").is_file())

    def test_main_kra_takes_priority_and_refreshes_fixtures(self):
        self.archive(self.game / "Kingdom Rush Genesis.exe", b"legacy:", legacy=True)
        runner.prepare_runtime(self.game)
        self.archive(self.game / "main.kra", b"current:")
        runner.prepare_runtime(self.game)
        self.assertEqual((self.workspace / "modding/originals/all/constants.lua").read_bytes(),
                         b"current:all/constants.lua")
        self.assertEqual((self.workspace / "modding/scratch/runtime/maps/level18_grid.lua").read_bytes(),
                         b"current:kr6/data/levels/level18_grid.lua")
        self.assertEqual((self.workspace / "modding/scratch/runtime/version.lua").read_bytes(),
                         b"current:version.lua")
        self.assertEqual((self.workspace / "modding/scratch/runtime/maps/level19_paths.lua").read_bytes(),
                         b"current:kr6/data/levels/level19_paths.lua")
        for level in range(22, 25):
            for kind in ("data", "paths", "grid"):
                name = f"level{level}_{kind}.lua"
                self.assertEqual((self.workspace / "modding/scratch/runtime/maps" / name).read_bytes(),
                                 f"current:kr6/data/levels/{name}".encode())
        self.assertEqual((self.workspace / "modding/scratch/runtime/maps/level21_grid_wave_boss.lua").read_bytes(),
                         b"current:kr6/data/levels/level21_grid_wave_boss.lua")

    def test_broken_current_archive_is_not_hidden_by_legacy_data(self):
        self.archive(self.game / "Kingdom Rush Genesis.exe", b"legacy:", legacy=True)
        (self.game / "main.kra").write_bytes(b"broken")
        with self.assertRaises(zipfile.BadZipFile):
            runner.prepare_runtime(self.game)

if __name__ == "__main__":
    unittest.main()
