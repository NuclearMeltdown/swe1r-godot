"""Installer boundary checks: Steam/GOG detection, read-only source, target protection, and launch scripts."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402
import import_saves  # noqa: E402
import install_port as installer  # noqa: E402


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "Original with Spaces"
        self.source.mkdir()
        (self.source / "swep1rcr.exe").write_bytes(b"test executable")
        for name in ["LEV01", "WAVS/22k", "Images", "Anims"]:
            (self.source / "DATA" / name).mkdir(parents=True, exist_ok=True)
        for name in installer.BLOCKS:
            (self.source / "DATA/LEV01" / name.upper()).write_bytes(b"original block")
        (self.source / "DATA/sounds.MAP").write_bytes(b"sound map")
        (self.source / "DATA/WAVS/22k/HELLO.WAV").write_bytes(b"wave")
        (self.source / "DATA/Anims/GOLDIE.ZNM").write_bytes(b"movie")

    def snapshot(self):
        return {str(p.relative_to(self.source)): hashlib.sha256(p.read_bytes()).hexdigest()
                for p in self.source.rglob("*") if p.is_file()}

    def test_case_insensitive_detection_and_unknown_exe(self):
        info = installer.source_info(self.source)
        self.assertEqual(info["missing"], [])
        self.assertTrue(info["assets_ready"])
        self.assertFalse(info["supported"])

    def test_staging_normalizes_copies_only(self):
        before = self.snapshot()
        stage = self.root / "staging"
        installer.normalize_source(self.source, stage, self.source / "swep1rcr.exe")
        self.assertTrue((stage / "SWEP1RCR.EXE").is_file())
        self.assertTrue((stage / "data/lev01/out_modelblock.bin").is_file())
        self.assertTrue((stage / "data/wavs/22K/hello.wav").is_file())
        self.assertTrue((stage / "data/anims/goldie.znm").is_file())
        self.assertEqual(before, self.snapshot())

    def test_target_cannot_overlap_original_or_unrelated_folder(self):
        for target in [self.source, self.source / "Port", self.root]:
            with self.subTest(target=target), self.assertRaises(ValueError):
                installer.validate_target(self.source, target)
        installer.validate_target(self.source, self.root / "Separate port")
        existing = self.root / "Existing port"
        existing.mkdir()
        with self.assertRaises(ValueError):
            installer.validate_target(self.source, existing)
        (existing / installer.MARKER).write_text("{}")
        installer.validate_target(self.source, existing)

    def test_unknown_binary_rejected_before_mutation(self):
        before = self.snapshot()
        args = argparse.Namespace(source=self.source, target=self.root / "Port", in_place=False, tables_exe=None,
                                  godot=self.root / "missing", ffmpeg=None, hd_pods="none", hd_fonts=False, steam_deck=True)
        with self.assertRaisesRegex(ValueError, "Unsupported SWEP1RCR.EXE"):
            installer.install(args, installer.Progress(None))
        self.assertFalse(args.target.exists())
        self.assertEqual(before, self.snapshot())

    def test_linux_launcher_quotes_spaces_and_uses_final_path(self):
        stage = self.root / "stage"
        stage.mkdir()
        final = self.root / 'Port 100% $game'
        with mock.patch.object(installer.os, "name", "posix"):
            installer.write_launchers(stage, "godot", True, final)
        shell = (stage / "Spielen.sh").read_text()
        desktop = (stage / "SWE1R-Godot.desktop").read_text()
        self.assertIn('"$ROOT/engine/godot" --path "$ROOT/game" -- --steam-deck "$@"', shell)
        self.assertNotIn(str(stage), desktop)
        self.assertIn('100%% \\$game', desktop)

    def test_steam_library_and_wrapped_exe_detection(self):
        steam = self.root / ".local/share/Steam/steamapps"
        steam.mkdir(parents=True)
        library = self.root / "External Steam Library"
        game = library / "steamapps/common/Star Wars Episode I Racer"
        (game / "mrgamefixer_data/bin").mkdir(parents=True)
        (game / "SWEP1RCR.EXE").write_bytes(b"wrapper")
        wrapped_exe = game / "mrgamefixer_data/bin/SWEP1RCR.EXE"
        wrapped_exe.write_bytes(b"real steam exe")
        (steam / "libraryfolders.vdf").write_text('"libraryfolders" { "0" { "path" "' + str(library).replace("\\", "\\\\") + '" } }')
        sources = installer.scan_sources(self.root)
        self.assertTrue(any(p["path"] == str(game.resolve()) for p in sources))

        # Mock check_exe so only the wrapped EXE passes section digest validation
        with mock.patch.object(exe_compat, "check_exe", side_effect=lambda p: (
            {"ok": True, "edition": "steam", "sha1": exe_compat.STEAM_SHA1, "path": str(p.resolve()), "reason": ""}
            if "mrgamefixer_data" in str(p) else
            {"ok": False, "edition": "unsupported", "sha1": "bad", "path": str(p.resolve()), "reason": "bad"}
        )):
            found = exe_compat.find_compatible_exe(game)
            self.assertTrue(found["ok"])
            self.assertEqual(found["edition"], "steam")
            self.assertEqual(Path(found["path"]), wrapped_exe.resolve())

    def test_status_reports_uninstalled_cleanly(self):
        empty_port = self.root / "PortStatus"
        empty_port.mkdir()
        st = installer.install_status(empty_port)
        self.assertFalse(st["installed"])
        self.assertFalse(st["godot_ready"])
        self.assertEqual(st["hd_pods"], "none")
        self.assertFalse(st["hd_fonts"])

    def test_save_discovery_and_non_destructive_import(self):
        import struct
        player_dir = self.source / "DATA" / "player"
        player_dir.mkdir(parents=True, exist_ok=True)
        sav = bytearray(4 + import_saves.SAVE_PROFILE_SIZE)
        struct.pack_into("<I", sav, 0, import_saves.SAVE_MAGIC)
        sav[4:10] = b"ANAKIN"
        sav[4 + 0x24] = 0
        struct.pack_into("<i", sav, 4 + 0x38, 1250)
        (player_dir / "ANAKIN.sav").write_bytes(sav)

        sav2 = bytearray(4 + import_saves.SAVE_PROFILE_SIZE)
        struct.pack_into("<I", sav2, 0, import_saves.SAVE_MAGIC)
        sav2[4:13] = b"TESTPILOT"
        (player_dir / "TESTPILOT.sav").write_bytes(sav2)

        tgfd = bytearray(4 + import_saves.SAVE_IMAGE_SIZE)
        struct.pack_into("<I", tgfd, 0, import_saves.SAVE_MAGIC)
        (player_dir / "tgfd.dat").write_bytes(tgfd)

        user_dir = self.root / "godot_user"
        (user_dir / "profiles").mkdir(parents=True)
        existing_json = user_dir / "profiles" / "testpilot.json"
        existing_json.write_text('{"name":"TestPilot","pilot":8}', encoding="utf-8")

        res = import_saves.import_saves(self.source, user_dir=user_dir)
        self.assertEqual(res["imported_profiles"], ["ANAKIN"])
        self.assertEqual(res["skipped_profiles"], ["TESTPILOT"])
        self.assertTrue(res["imported_tgfd"])
        self.assertTrue((user_dir / "profiles" / "anakin.sav").is_file())
        self.assertEqual(existing_json.read_text(encoding="utf-8"), '{"name":"TestPilot","pilot":8}')
        # Second run must skip ANAKIN and tgfd.dat safely
        res2 = import_saves.import_saves(self.source, user_dir=user_dir)
        self.assertEqual(res2["imported_profiles"], [])
        self.assertFalse(res2["imported_tgfd"])
        self.assertTrue(res2["skipped_tgfd"])


if __name__ == "__main__":
    unittest.main()
