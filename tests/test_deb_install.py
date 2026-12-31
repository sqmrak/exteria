import os
import re
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class DebInstallTests(unittest.TestCase):
    def install(self, rootless=False, marker=False, failure=False, registration=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            payload = root / "var/jb/Applications/Exteria.app"
            payload.mkdir(parents=True)
            (root / "Applications").mkdir()
            (root / "var/mobile").mkdir(parents=True)
            if rootless:
                (root / "var/jb/.procursus_strapped").touch()
            if registration is not None:
                cache = root / "var/jb/usr/bin/uicache"
                cache.parent.mkdir(parents=True)
                cache.write_text('#!/bin/sh\necho "register ${1:-all}" >> "$LOG"\n' + registration + '\n')
                cache.chmod(0o755)
            if marker:
                prefs = root / "var/mobile/Library/Preferences"
                prefs.mkdir(parents=True)
                (prefs / ".exteria-show-internal-apps").touch()

            app = payload / "Exteria"
            app.write_text('#!/bin/sh\necho "$@" >> "$LOG"\nexit "$STATUS"\n')
            app.chmod(0o755)
            log = root / "calls"
            log.touch()
            script = (ROOT / "packaging/deb/postinst").read_text()
            if not rootless:
                script = script.replace("${JBROOT}/usr/", "/usr/")
            script = re.sub(r"(?<![\w/}])/(?=var/|Applications/|usr/|bin/)", str(root) + "/", script)
            env = dict(os.environ, LOG=str(log), STATUS=str(int(failure)))
            result = subprocess.run(["sh", "-c", "chown() { return 0; }\n" + script], env=env)
            self.assertEqual(result.returncode, int(failure or registration == "exit 1"))
            return log.read_text().splitlines()

    def test_internal_apps(self):
        info = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
        self.assertNotIn("SBInternalAppTag", info.get("SBAppTags", []))
        self.assertEqual(self.install(), [])
        self.assertEqual(self.install(rootless=True, marker=True), [])
        self.assertEqual(self.install(marker=True), ["--system-notifications off"])
        self.assertEqual(self.install(marker=True, failure=True), ["--system-notifications off"])

    def test_rootless_registration(self):
        self.assertEqual(self.install(rootless=True, registration="exit 0"), ["register -p"])
        self.assertEqual(self.install(rootless=True, registration='[ "$#" -eq 0 ]'), ["register -p", "register all"])
        self.assertEqual(self.install(rootless=True, registration="exit 1"), ["register -p", "register all"])
