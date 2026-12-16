import subprocess
import tempfile
import unittest
from pathlib import Path


PREINST = Path(__file__).resolve().parents[2] / "packaging/deb/preinst"


class DebInstall(unittest.TestCase):
    def check_install(self, root, action, expected):
        script = PREINST.read_text().replace("/var/", str(root / "var") + "/")
        result = subprocess.run(["sh", "-c", script, "preinst", action], capture_output=True, text=True)
        self.assertEqual(result.returncode, expected, result.stderr)
        if expected:
            self.assertIn("IPA", result.stderr)

    def test_deb_upgrade(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.check_install(root, "install", 0)
            for path in ("var/jb/Applications", "Applications"):
                app = root / path / "Exteria.app"
                app.mkdir(parents=True)
                (app / "Exteria").touch()
                (app / "Info.plist").touch()
            self.check_install(root, "upgrade", 0)

    def test_existing_ipa(self):
        for path in ("containers/Bundle/Application", "mobile/Containers/Bundle/Application", "mobile/Applications"):
            with self.subTest(path=path), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                app = root / "var" / path / "uuid" / "Exteria.app"
                app.mkdir(parents=True)
                (app / "Info.plist").touch()
                self.check_install(root, "install", 0)
                (app / "Exteria").touch()
                self.check_install(root, "install", 1)
                self.check_install(root, "upgrade", 1)
                self.check_install(root, "abort-upgrade", 0)
