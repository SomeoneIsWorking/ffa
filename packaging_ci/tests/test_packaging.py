"""Positive and negative tests for the packaging owners.

Run with ``uv run --frozen python -m unittest discover -s packaging_ci/tests``.
"""

from __future__ import annotations

import os
import pathlib
import shutil
import sys
import tarfile
import tempfile
import unittest
import zipfile

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT))

from packaging_ci import cli, engine, manifest, package, verify_package


class ManifestTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workspace = pathlib.Path(tempfile.mkdtemp(prefix="ffa-packaging-test-"))
        self.addCleanup(shutil.rmtree, self.workspace, ignore_errors=True)

    def _fake_repository(self) -> pathlib.Path:
        root = self.workspace / "repo"
        (root / "love").mkdir(parents=True)
        (root / "data" / "diorama").mkdir(parents=True)
        (root / "data" / "ui").mkdir(parents=True)
        (root / "main.lua").write_text("-- product\n")
        (root / "conf.lua").write_text("-- conf\n")
        (root / "love" / "app.lua").write_text("-- app\n")
        (root / "data" / "diorama" / "terrain.txt").write_text("-- terrain\n")
        (root / "data" / "ui" / "controls.rml").write_text("-- ui\n")
        return root

    def test_collects_exactly_the_declared_entries(self) -> None:
        root = self._fake_repository()
        staged = manifest.collect_game_files(root)
        self.assertEqual(
            [file.relative.as_posix() for file in staged],
            ["conf.lua", "data/diorama/terrain.txt", "data/ui/controls.rml", "love/app.lua", "main.lua"],
        )

    def test_private_generated_cache_is_never_staged(self) -> None:
        root = self._fake_repository()
        (root / "data" / "generated").mkdir()
        (root / "data" / "generated" / "ffa-dx.gbc").write_bytes(b"\x00" * 16)
        staged = manifest.collect_game_files(root)
        self.assertNotIn("data/generated/ffa-dx.gbc", [file.relative.as_posix() for file in staged])

    def test_rom_drop_in_is_refused_not_silently_dropped(self) -> None:
        root = self._fake_repository()
        (root / "love" / "rom.gb").write_bytes(b"\x00" * 16)
        with self.assertRaises(manifest.GameContentError):
            manifest.collect_game_files(root)

    def test_missing_entry_is_an_error(self) -> None:
        root = self._fake_repository()
        shutil.rmtree(root / "data" / "ui")
        with self.assertRaises(FileNotFoundError):
            manifest.collect_game_files(root)

    def test_content_audit_ignores_control_files_but_catches_content(self) -> None:
        self.assertEqual(
            manifest.content_violations([".gitignore", "love/app.lua", "docs/codemap.md"]), []
        )
        self.assertEqual(
            manifest.content_violations([".gitignore", "love/rom.gb", "data/generated/ffa-dx.gbc"]),
            ["love/rom.gb", "data/generated/ffa-dx.gbc"],
        )

    def test_unpackable_rejects_control_files_in_a_game_tree(self) -> None:
        root = self._fake_repository()
        (root / "love" / ".env").write_text("FFA_ROM=/games/rom.gb\n")
        with self.assertRaises(manifest.GameContentError):
            manifest.collect_game_files(root)

    def test_real_repository_tracks_no_game_content(self) -> None:
        self.assertEqual(manifest.content_violations(manifest.tracked_files(REPO_ROOT)), [])

    def test_real_repository_has_no_game_content_in_the_manifest(self) -> None:
        staged = manifest.collect_game_files(REPO_ROOT)
        self.assertGreater(len(staged), 100)
        self.assertIn("love/app.lua", [file.relative.as_posix() for file in staged])
        for file in staged:
            self.assertFalse(manifest.is_game_content(file.source), file.source)


class ArchiveTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workspace = pathlib.Path(tempfile.mkdtemp(prefix="ffa-packaging-archive-"))
        self.addCleanup(shutil.rmtree, self.workspace, ignore_errors=True)

    def test_tar_and_zip_are_deterministic(self) -> None:
        tree = self.workspace / "tree"
        (tree / "sub").mkdir(parents=True)
        (tree / "sub" / "file.txt").write_text("payload\n")
        first = package.tar_gz(tree, self.workspace / "a.tar.gz", "root")
        second = package.tar_gz(tree, self.workspace / "b.tar.gz", "root")
        self.assertEqual(first.read_bytes(), second.read_bytes())
        zipped = package.zip_path(tree, self.workspace / "a.zip", "root")
        with zipfile.ZipFile(zipped) as bundle:
            self.assertEqual(sorted(bundle.namelist()), ["root/sub", "root/sub/file.txt"])

    def test_tar_normalises_source_timestamps(self) -> None:
        tree = self.workspace / "tree3"
        tree.mkdir()
        source = tree / "file.txt"
        source.write_text("payload\n")
        first = package.tar_gz(tree, self.workspace / "d.tar.gz", "root")
        os.utime(source, (0, 0))
        second = package.tar_gz(tree, self.workspace / "e.tar.gz", "root")
        self.assertEqual(first.read_bytes(), second.read_bytes())

    def test_tar_uses_a_fixed_timestamp(self) -> None:
        tree = self.workspace / "tree2"
        tree.mkdir()
        (tree / "file.txt").write_text("payload\n")
        archive = package.tar_gz(tree, self.workspace / "c.tar.gz", "root")
        with tarfile.open(archive) as tar:
            for member in tar.getmembers():
                self.assertEqual(member.mtime, package.FIXED_TIMESTAMP)
                self.assertEqual((member.uid, member.gid), (0, 0))


class VerificationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workspace = pathlib.Path(tempfile.mkdtemp(prefix="ffa-packaging-verify-"))
        self.addCleanup(shutil.rmtree, self.workspace, ignore_errors=True)

    def _broken_archive(self, members: dict[str, bytes]) -> pathlib.Path:
        archive = self.workspace / "broken.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            for name, payload in members.items():
                info = tarfile.TarInfo(f"{package.APP_NAME}/{name}")
                info.size = len(payload)
                info.mtime = package.FIXED_TIMESTAMP
                tar.addfile(info, __import__("io").BytesIO(payload))
        return archive

    def test_shipped_game_content_is_rejected(self) -> None:
        archive = self._broken_archive({
            "main.lua": b"--\n",
            "conf.lua": b"--\n",
            "love/app.lua": b"--\n",
            "data/diorama": b"", "data/ui": b"", "rom.gb": b"\x00" * 8,
        })
        with self.assertRaises(verify_package.PackageVerificationError):
            verify_package.verify(archive, self.workspace)

    def test_missing_root_is_rejected(self) -> None:
        archive = self.workspace / "wrong-root.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            info = tarfile.TarInfo("elsewhere/main.lua")
            info.size = 0
            tar.addfile(info)
        with self.assertRaises(verify_package.PackageVerificationError):
            verify_package.verify(archive, self.workspace)

    def test_missing_archive_is_rejected(self) -> None:
        with self.assertRaises(verify_package.PackageVerificationError):
            verify_package.verify(self.workspace / "absent.tar.gz", self.workspace)


class EngineTests(unittest.TestCase):
    def test_unqualified_platform_is_refused(self) -> None:
        with self.assertRaises(engine.EngineUnavailable) as caught:
            engine.refuse_unqualified(engine.PLATFORM_WINDOWS)
        self.assertIn("not qualified", str(caught.exception))

    def test_every_platform_names_an_install_command(self) -> None:
        for platform in engine.DEPENDENCY_COMMANDS:
            command = engine.dependency_command(platform)
            self.assertTrue(command.strip(), platform)

    def test_missing_fork_names_the_revision_and_build_steps(self) -> None:
        workspace = pathlib.Path(tempfile.mkdtemp(prefix="ffa-packaging-engine-"))
        self.addCleanup(shutil.rmtree, workspace, ignore_errors=True)
        empty = workspace / "repo"
        empty.mkdir()
        with self.assertRaises(engine.EngineUnavailable) as caught:
            engine.find_engine(None, empty)
        message = str(caught.exception)
        self.assertIn(engine.FORK_REVISION, message)
        self.assertIn("cmake", message)


class CliTests(unittest.TestCase):
    def test_host_platform_is_declared(self) -> None:
        self.assertIn(cli.host_platform(), engine.DEPENDENCY_COMMANDS)

    def test_version_comes_from_pyproject(self) -> None:
        self.assertEqual(package.project_version(REPO_ROOT), "0.1.0")


if __name__ == "__main__":
    unittest.main()