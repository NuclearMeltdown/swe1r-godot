"""Installer boundary checks: Steam/GOG detection, read-only source, target protection, and launch scripts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import convert_znm  # noqa: E402
import exe_compat  # noqa: E402
import gzip
import io
import import_language_pack  # noqa: E402
import import_saves  # noqa: E402
import install_port as installer  # noqa: E402
import steam_shortcut  # noqa: E402
import zipfile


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

    def test_import_language_pack_folder_zip_status_and_remove(self):
        port = self.root / "loc_port"
        data_dir = port / "game" / "data"
        (data_dir / "tracks" / "24").mkdir(parents=True)
        (data_dir / "sounds").mkdir(parents=True)
        (data_dir / "setup.json").write_text('{"edition":"steam"}', encoding="utf-8")
        (data_dir / "tracks/24/track.json").write_text("{}", encoding="utf-8")
        (data_dir / "texts.json").write_text('{"M374":"Tournament","TAUNT0":"Fast"}', encoding="utf-8")
        (data_dir / "sounds/names.json").write_text('{"ani_hello.wav":42}', encoding="utf-8")

        pack_dir = self.root / "fr_pack"
        (pack_dir / "wavs" / "22k").mkdir(parents=True)
        (pack_dir / "racer.tab").write_bytes(b"MONDOTEXT_H_0374\tTournoi FR\r\n")
        (pack_dir / "wavs" / "22k" / "ANI_HELLO.WAV").write_bytes(b"RIFFtest")

        mf = import_language_pack.import_pack("fr", pack_dir, data_dir)
        self.assertTrue(mf["texts"])
        self.assertEqual(mf["sounds"], 1)
        self.assertEqual(mf["videos"], 0)
        self.assertTrue((data_dir / "locales/fr/sounds/42.wav").is_file())
        self.assertTrue((data_dir / "locales/fr/sounds/.gdignore").is_file())
        self.assertEqual(json.loads((data_dir / "locales/fr/texts.json").read_text(encoding="utf-8"))["M374"], "Tournoi FR")

        st = installer.install_status(port)
        self.assertEqual(st["language_packs"]["fr"]["sounds"], 1)
        self.assertTrue(st["language_packs"]["fr"]["texts"])

        # ZIP pack import + zip-slip guard
        zip_path = self.root / "es_pack.zip"
        with zipfile.ZipFile(zip_path, "w") as zf:
            zf.writestr("es/racer.tab", "MONDOTEXT_H_0374\tTorneo ES\r\n")
            zf.writestr("es/ani_hello.wav", b"RIFFes")
        mf_es = import_language_pack.import_pack("es", zip_path, data_dir)
        self.assertEqual(mf_es["sounds"], 1)
        self.assertTrue((data_dir / "locales/es/sounds/42.wav").is_file())

        bad_zip = self.root / "bad_pack.zip"
        with zipfile.ZipFile(bad_zip, "w") as zf:
            zf.writestr("../escape.wav", b"bad")
        with self.assertRaisesRegex(ValueError, "Unsafe archive entry"):
            import_language_pack.import_pack("it", bad_zip, data_dir)

        rem = import_language_pack.remove_pack("fr", data_dir)
        self.assertTrue(rem["removed"])
        self.assertFalse((data_dir / "locales/fr").exists())

    def test_get_ffmpeg_ignores_wrong_platform_binary(self):
        fake_root = self.root / "fake_root"
        lin_ff = fake_root / ".runtime" / "ffmpeg-n9-lin" / "bin" / "ffmpeg"
        win_ff = fake_root / ".runtime" / "ffmpeg-n9-win" / "bin" / "ffmpeg.exe"
        lin_ff.parent.mkdir(parents=True)
        win_ff.parent.mkdir(parents=True)
        lin_ff.write_bytes(b"ELF")
        win_ff.write_bytes(b"MZ")
        with mock.patch.object(installer, "ROOT", fake_root), \
             mock.patch.object(installer.shutil, "which", return_value=None):
            got = installer.get_ffmpeg(None, installer.Progress(None), optional=True)
        if installer.os.name == "nt":
            self.assertEqual(got, win_ff)
        else:
            self.assertEqual(got, lin_ff)

    def test_convert_znm_progress_parsing_and_callback_events(self):
        self.assertEqual(convert_znm._parse_progress_us("out_time_us=1250000"), 1250000)
        self.assertEqual(convert_znm._parse_progress_us("out_time=00:00:13.500000"), 13500000)
        self.assertIsNone(convert_znm._parse_progress_us("out_time=N/A"))
        self.assertAlmostEqual(
            convert_znm._probe_duration_s({"format": {"duration": "27.0"}}, {"duration": "26.5"}), 27.0
        )
        self.assertAlmostEqual(
            convert_znm._probe_duration_s({}, {"nb_frames": "405", "r_frame_rate": "15/1"}), 27.0
        )

        anims = self.root / "anims"
        anims.mkdir()
        for clip in ("Goldie", "PlanetA"):
            with gzip.open(anims / f"{clip}.znm", "wb") as f:
                f.write(b"fake-snm")
        out_dir = self.root / "vid_out"
        fake_ff = self.root / "ffmpeg.exe"
        fake_ff.write_bytes(b"MZ")

        probe_json = json.dumps({
            "format": {"duration": "20.0"},
            "streams": [{"codec_type": "video", "codec_name": "sanm", "width": 640, "height": 272},
                        {"codec_type": "audio"}],
        })

        class _FakeProc:
            def __init__(self, lines):
                self.stdout = io.StringIO("\n".join(lines) + "\n")
            def wait(self):
                return 0

        events: list[dict] = []

        def fake_popen(cmd, **kwargs):
            out_path = Path(cmd[-1])
            out_path.write_bytes(b"encoded")
            if "-c:v" in cmd:
                return _FakeProc(["out_time_us=5000000", "out_time_us=10000000", "out_time_us=20000000", "progress=end"])
            return _FakeProc(["out_time_us=20000000", "progress=end"])

        with mock.patch.object(convert_znm.subprocess, "check_output", return_value=probe_json), \
             mock.patch.object(convert_znm.subprocess, "Popen", side_effect=fake_popen):
            total = convert_znm.convert(
                anims, fake_ff, ["Goldie", "MissingClip", "PlanetA"],
                output=out_dir, skip_missing=True, progress_cb=events.append,
            )

        self.assertEqual(total, 2)
        self.assertTrue((out_dir / "Goldie.ogv").is_file())
        self.assertTrue((out_dir / "PlanetA.mp3").is_file())
        self.assertGreater(len(events), 4)
        self.assertEqual(events[0]["clip_index"], 1)
        self.assertEqual(events[0]["clip_total"], 2)
        self.assertEqual(events[0]["clip_name"], "Goldie")
        self.assertEqual(events[0]["clip_percent"], 0)
        self.assertEqual(events[-1]["clip_index"], 2)
        self.assertEqual(events[-1]["clip_total"], 2)
        self.assertEqual(events[-1]["clip_name"], "PlanetA")
        self.assertEqual(events[-1]["clip_percent"], 100)
        self.assertEqual(events[-1]["percent"], 100)

    def test_release_runtime_pck_status_and_artwork_invocation(self):
        import package_release as pr
        self.assertEqual(pr.ARCHIVE_REMAP.get("tools/build/packs/game.pck"), "engine/game.pck")
        self.assertEqual(pr.ARCHIVE_REMAP.get("tools/build/packs/patcher.pck"), "engine/patcher.pck")
        self.assertEqual(
            pr.ARCHIVE_REMAP.get("engine/editor_data/export_templates/4.7.2.stable/windows_release_x86_64.exe"),
            "engine/SWE1R-Godot-Runtime.exe",
        )
        self.assertNotIn("engine/Godot_v4.7.2-stable_win64.exe", pr.WIN_ENGINE_FILES)

        port = self.root / "pck_port"
        (port / "game" / "data" / "tracks" / "24").mkdir(parents=True)
        (port / "game" / "data" / "setup.json").write_text('{"edition":"steam"}', encoding="utf-8")
        (port / "game" / "data" / "tracks/24/track.json").write_text("{}", encoding="utf-8")
        (port / "engine").mkdir(parents=True)
        (port / "engine" / "game.pck").write_bytes(b"GDPC")
        (port / "engine" / "patcher.pck").write_bytes(b"GDPC")
        rt = port / "engine" / "SWE1R-Godot-Runtime.exe"
        rt.write_bytes(b"MZ")

        st = installer.install_status(port)
        self.assertTrue(st["installed"])
        self.assertTrue(st["godot_ready"])
        self.assertEqual(steam_shortcut._find_godot_binary(port), rt)

        badge = self.root / "badge.png"
        badge.write_bytes(b"png")
        src = self.root / "src.jpg"
        src.write_bytes(b"jpg")
        dst = self.root / "out.png"

        def _fake_run(cmd, **kwargs):
            dst.write_bytes(b"badged-png")
            return mock.Mock(returncode=0)

        with mock.patch.object(steam_shortcut.subprocess, "run", side_effect=_fake_run) as mrun:
            ok = steam_shortcut._compose_or_copy(src, dst, "bl", 0.16, 22, rt, self.root / "missing.gd", badge)
        self.assertTrue(ok)
        called = mrun.call_args[0][0]
        self.assertTrue(called[0].endswith("patcher.exe"))
        self.assertNotIn("--script", called)
        self.assertIn("--compose-artwork", called)

    def test_launcher_runtime_link_race_and_locked_stale_recovery(self):
        lin_launcher = installer.ROOT / "SWE1R-Godot"
        raw_lin = lin_launcher.read_bytes()
        self.assertNotIn(b"\r\n", raw_lin)
        lin_text = raw_lin.decode("utf-8")
        self.assertIn('mv -f "$tmp" "$dst"', lin_text)

        win_launcher = installer.ROOT / "tools" / "build" / "SWE1R-Godot.exe"
        if os.name != "nt" or not win_launcher.is_file():
            return
        sys_root = Path(os.environ.get("SystemRoot", "C:/Windows")) / "System32"
        whoami = sys_root / "whoami.exe"
        ping = sys_root / "ping.exe"
        if not (whoami.is_file() and ping.is_file()):
            return

        def _stage(name: str, runtime_src: Path) -> Path:
            port = self.root / name
            (port / "engine").mkdir(parents=True)
            (port / "game" / "data").mkdir(parents=True)
            (port / "game" / "data" / "setup.json").write_text('{"edition":"steam"}', encoding="utf-8")
            shutil.copy2(win_launcher, port / "SWE1R-Godot.exe")
            shutil.copy2(runtime_src, port / "engine" / "SWE1R-Godot-Runtime.exe")
            (port / "engine" / "game.pck").write_bytes(b"GDPC")
            (port / "engine" / "patcher.pck").write_bytes(b"GDPC")
            return port

        # Concurrent --play race must succeed cleanly without sharing-violation failure
        p_race = _stage("win_race", whoami)
        procs = [subprocess.Popen([str(p_race / "SWE1R-Godot.exe"), "--play"], cwd=str(p_race)) for _ in range(4)]
        rcs = [p.wait(timeout=10) for p in procs]
        self.assertEqual(rcs, [0, 0, 0, 0])
        self.assertEqual(
            (p_race / "engine" / "game.exe").stat().st_ino,
            (p_race / "engine" / "SWE1R-Godot-Runtime.exe").stat().st_ino,
        )

        # Running stale game.exe must be moved aside and replaced, then cleaned up on next launch
        p_stale = _stage("win_stale", whoami)
        stale_game = p_stale / "engine" / "game.exe"
        shutil.copy2(ping, stale_game)
        running = subprocess.Popen(
            [str(stale_game), "-n", "30", "127.0.0.1"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        try:
            res = subprocess.run([str(p_stale / "SWE1R-Godot.exe"), "--play"], cwd=str(p_stale), timeout=10)
            self.assertEqual(res.returncode, 0)
            self.assertEqual(
                (p_stale / "engine" / "game.exe").stat().st_ino,
                (p_stale / "engine" / "SWE1R-Godot-Runtime.exe").stat().st_ino,
            )
            self.assertTrue((p_stale / "engine" / ".game.exe.old").is_file())
        finally:
            running.terminate()
            running.wait(timeout=5)
        res2 = subprocess.run([str(p_stale / "SWE1R-Godot.exe"), "--play"], cwd=str(p_stale), timeout=10)
        self.assertEqual(res2.returncode, 0)
        self.assertFalse((p_stale / "engine" / ".game.exe.old").exists())

        # Wait briefly for detached whoami.exe stub children to exit before TemporaryDirectory cleanup
        import time
        for check_path in (
            p_race / "engine" / "game.exe",
            p_race / "engine" / "SWE1R-Godot-Runtime.exe",
            p_stale / "engine" / "game.exe",
            p_stale / "engine" / "SWE1R-Godot-Runtime.exe",
        ):
            for _ in range(40):
                try:
                    check_path.unlink()
                    break
                except PermissionError:
                    time.sleep(0.05)


if __name__ == "__main__":
    unittest.main()
