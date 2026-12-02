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
import steam_shortcut  # noqa: E402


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

    def test_single_executable_launchers_and_desktop_escaping(self):
        stage_lin = self.root / "stage_lin"
        stage_lin.mkdir()
        with mock.patch.object(installer.os, "name", "posix"):
            installer.write_launchers(stage_lin, "godot", True, self.root / 'Port 100% $game')
        self.assertTrue((stage_lin / "SWE1R-Godot").is_file())
        self.assertFalse((stage_lin / "Play.sh").exists())
        self.assertFalse((stage_lin / "Spielen.sh").exists())
        self.assertFalse((stage_lin / "SWE1R-Godot.desktop").exists())

        stage_win = self.root / "stage_win"
        stage_win.mkdir()
        with mock.patch.object(installer.os, "name", "nt"):
            installer.write_launchers(stage_win, "godot.exe", False)
        self.assertTrue((stage_win / "SWE1R-Godot.exe").is_file())
        self.assertEqual(list(stage_win.glob("*.bat")), [])

        stage_desk = self.root / "stage_desk"
        (stage_desk / "game" / "data").mkdir(parents=True)
        (stage_desk / "SWE1R-Godot").write_text("#!/usr/bin/env bash\n", encoding="utf-8", newline="\n")
        (stage_desk / "game" / "data" / "application.png").write_bytes(b"png")
        desktop_file = steam_shortcut.write_desktop_entry(
            stage_desk,
            script_path=self.root / 'Port 100% $game' / "SWE1R-Godot",
            icon_path=stage_desk / "game" / "data" / "application.png",
        )
        desktop = desktop_file.read_text(encoding="utf-8")
        self.assertIn('100%% \\$game', desktop)
        self.assertIn('Icon=', desktop)
        self.assertIn('application.png', desktop)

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

    def _make_deck_port(self, single_exec: bool = True) -> Path:
        port = self.root / "SWE1R-Godot Deck"
        (port / "game" / "data").mkdir(parents=True)
        if single_exec:
            (port / "SWE1R-Godot").write_text("#!/usr/bin/env bash\necho ok\n", encoding="utf-8", newline="\n")
        else:
            (port / "Play.sh").write_text("#!/usr/bin/env bash\necho ok\n", encoding="utf-8", newline="\n")
        (port / "game" / "data" / "application.png").write_bytes(b"fake-png")
        return port

    def test_steam_shortcut_create_preserve_update_remove_and_artwork(self):
        port = self._make_deck_port(single_exec=True)
        fake_home = self.root / "home"
        acc_cfg = fake_home / ".local" / "share" / "Steam" / "userdata" / "12345678" / "config"
        acc_cfg.mkdir(parents=True)
        cache_dir = fake_home / ".local" / "share" / "Steam" / "appcache" / "librarycache" / "808910" / "abc123"
        cache_dir.mkdir(parents=True)
        (cache_dir / "library_600x900.jpg").write_bytes(b"capsule-jpg-data" * 10)
        (cache_dir / "header.jpg").write_bytes(b"header-jpg-data" * 10)
        (cache_dir / "library_hero.jpg").write_bytes(b"hero-jpg-data" * 10)
        vdf_path = acc_cfg / "shortcuts.vdf"

        existing_retro = [
            (steam_shortcut.TAG_UINT32, "appid", 0x99887766),
            (steam_shortcut.TAG_STRING, "AppName", "RetroArch"),
            (steam_shortcut.TAG_STRING, "Exe", '"/app/retroarch"'),
            (steam_shortcut.TAG_FLOAT32, "ExtraFloat", b"\x00\x00\x80\x3f"),
            (steam_shortcut.TAG_WSTRING, "WideNote", "ok".encode("utf-16-le") + b"\x00\x00"),
            (steam_shortcut.TAG_UINT64, "ExtraU64", b"\x01\x02\x03\x04\x05\x06\x07\x08"),
            (steam_shortcut.TAG_UINT32, "LastPlayTime", 1700000000),
            (steam_shortcut.TAG_MAP, "tags", [(steam_shortcut.TAG_STRING, "0", "Emulation")]),
        ]
        legacy_swe = [
            (steam_shortcut.TAG_UINT32, "appid", 0x81234567),
            (steam_shortcut.TAG_STRING, "AppName", "SWE1R-Godot"),
            (steam_shortcut.TAG_STRING, "Exe", f'"{port / "Play.sh"}"'),
            (steam_shortcut.TAG_UINT32, "LastPlayTime", 1733000000),
            (steam_shortcut.TAG_MAP, "tags", [(steam_shortcut.TAG_STRING, "0", "Favorites")]),
        ]
        orig_bytes = steam_shortcut.dumps_vdf([
            (steam_shortcut.TAG_MAP, "shortcuts", [
                (steam_shortcut.TAG_MAP, "0", existing_retro),
                (steam_shortcut.TAG_MAP, "1", legacy_swe),
            ]),
        ])
        vdf_path.write_bytes(orig_bytes)

        with mock.patch.object(steam_shortcut, "is_steam_running", return_value=False):
            res = steam_shortcut.add_shortcut(port, close_steam=False, home=fake_home, fetch_artwork=False)
        self.assertEqual(res["accounts"], ["12345678"])
        self.assertEqual(res["added"], 0)
        self.assertEqual(res["updated"], 1)
        self.assertEqual(res["launch_options"], "--play")
        self.assertEqual((acc_cfg / "shortcuts.vdf.swe1r-backup").read_bytes(), orig_bytes)

        raw = vdf_path.read_bytes()
        self.assertTrue(raw.startswith(b"\x00shortcuts\x00"))
        self.assertTrue(raw.endswith(b"\x08\x08"))
        parsed = steam_shortcut.loads_vdf(raw)
        entries = parsed[0][2]
        self.assertEqual(len(entries), 2)
        self.assertEqual(entries[0][1], "0")
        self.assertEqual(entries[0][2], existing_retro)

        swe_entry = entries[1][2]
        self.assertEqual(entries[1][1], "1")
        swe_map = steam_shortcut._entry_dict(swe_entry)
        expected_exe = f'"{(port / "SWE1R-Godot").resolve()}"'
        self.assertEqual(swe_map["appname"][1], "SWE1R-Godot")
        self.assertEqual(swe_map["exe"][1], expected_exe)
        self.assertEqual(swe_map["launchoptions"][1], "--play")
        self.assertEqual(swe_map["startdir"][1], f'"{port.resolve()}"')
        self.assertEqual(swe_map["icon"][1], str((port / "game" / "data" / "application.png").resolve()))
        self.assertEqual(swe_map["lastplaytime"][1], 1733000000)
        self.assertEqual(swe_map["tags"][1], [(steam_shortcut.TAG_STRING, "0", "Favorites")])
        appid_u = swe_map["appid"][1] & 0xFFFFFFFF
        self.assertEqual(appid_u & 0x80000000, 0x80000000)
        self.assertTrue((acc_cfg / "grid" / f"{appid_u}p.png").is_file())
        self.assertTrue((acc_cfg / "grid" / f"{appid_u}.png").is_file())
        self.assertTrue((acc_cfg / "grid" / f"{appid_u}_hero.jpg").is_file())

        with mock.patch.object(steam_shortcut, "is_steam_running", return_value=False):
            st = steam_shortcut.shortcut_status(port, home=fake_home)
            self.assertTrue(st["installed"])
            rem = steam_shortcut.remove_shortcut(port, close_steam=False, home=fake_home)
            st_after = steam_shortcut.shortcut_status(port, home=fake_home)
        self.assertEqual(rem["removed"], 1)
        self.assertFalse(st_after["installed"])
        self.assertFalse((acc_cfg / "grid" / f"{appid_u}p.png").exists())
        self.assertFalse((acc_cfg / "grid" / f"{appid_u}.png").exists())
        self.assertFalse((acc_cfg / "grid" / f"{appid_u}_hero.jpg").exists())
        rem_entries = steam_shortcut.loads_vdf(vdf_path.read_bytes())[0][2]
        self.assertEqual(len(rem_entries), 1)
        self.assertEqual(rem_entries[0][2], existing_retro)

    def test_release_layout_single_executables(self):
        import package_release as pr
        self.assertEqual(pr.WIN_ROOT_FILES, ["tools/build/SWE1R-Godot.exe"])
        self.assertEqual(pr.ARCHIVE_REMAP.get("tools/build/SWE1R-Godot.exe"), "SWE1R-Godot.exe")
        self.assertEqual(pr.LINUX_ROOT_FILES, ["SWE1R-Godot", "docs/steam-deck.md"])
        self.assertIn(".bat", pr.FORBIDDEN_EXTS)
        self.assertIn(".sh", pr.FORBIDDEN_EXTS)

    def test_steam_shortcut_deduplicates_symlinks_and_skips_uid_zero(self):
        fake_home = self.root / "home_uid"
        real_ud = fake_home / ".local" / "share" / "Steam" / "userdata"
        (real_ud / "0" / "config").mkdir(parents=True)
        (real_ud / "987654" / "config").mkdir(parents=True)
        steam_alt = fake_home / ".steam" / "steam"
        steam_alt.mkdir(parents=True)
        alt_ud = steam_alt / "userdata"
        try:
            alt_ud.symlink_to(real_ud, target_is_directory=True)
        except OSError:
            alt_ud.mkdir()
            (alt_ud / "0").mkdir()
        accounts = steam_shortcut.find_steam_userdata_dirs(fake_home)
        self.assertEqual([a.name for a in accounts], ["987654"])

    def test_steam_shortcut_graceful_shutdown_and_timeout_guard(self):
        port = self._make_deck_port()
        fake_home = self.root / "home_shut"
        (fake_home / ".local" / "share" / "Steam" / "userdata" / "55555" / "config").mkdir(parents=True)
        vdf_path = fake_home / ".local" / "share" / "Steam" / "userdata" / "55555" / "config" / "shortcuts.vdf"

        # Shutdown succeeds before timeout -> writes shortcuts.vdf cleanly
        with mock.patch.object(steam_shortcut, "is_steam_running", side_effect=[True, True, False]), \
             mock.patch.object(steam_shortcut.shutil, "which", side_effect=lambda n: "/usr/bin/steam" if n == "steam" else None), \
             mock.patch.object(steam_shortcut.subprocess, "run") as mock_run, \
             mock.patch.object(steam_shortcut.time, "sleep"):
            res = steam_shortcut.add_shortcut(port, close_steam=True, home=fake_home)
        mock_run.assert_called_once()
        self.assertEqual(mock_run.call_args[0][0], ["/usr/bin/steam", "-shutdown"])
        self.assertTrue(res["steam_closed"])
        self.assertTrue(vdf_path.is_file())

        # Timeout while Steam refuses to exit -> aborts cleanly without mutating shortcuts.vdf
        vdf_path.unlink()
        ticks = iter([0.0, 0.0, 5.0, 15.0])
        with mock.patch.object(steam_shortcut, "is_steam_running", return_value=True), \
             mock.patch.object(steam_shortcut.shutil, "which", return_value=None), \
             mock.patch.object(steam_shortcut.time, "monotonic", side_effect=lambda: next(ticks)), \
             mock.patch.object(steam_shortcut.time, "sleep"):
            with self.assertRaisesRegex(RuntimeError, "Steam is still running"):
                steam_shortcut.add_shortcut(port, close_steam=True, home=fake_home)
        self.assertFalse(vdf_path.exists())

    def test_steam_shortcut_refuses_corrupt_vdf(self):
        port = self._make_deck_port()
        fake_home = self.root / "home_bad"
        acc_cfg = fake_home / ".local" / "share" / "Steam" / "userdata" / "77777" / "config"
        acc_cfg.mkdir(parents=True)
        vdf_path = acc_cfg / "shortcuts.vdf"
        corrupt = b"not-a-valid-binary-vdf-file"
        vdf_path.write_bytes(corrupt)

        with mock.patch.object(steam_shortcut, "is_steam_running", return_value=False):
            with self.assertRaisesRegex(ValueError, "could not be parsed safely"):
                steam_shortcut.add_shortcut(port, close_steam=False, home=fake_home)
        self.assertEqual(vdf_path.read_bytes(), corrupt)


if __name__ == "__main__":
    unittest.main()
