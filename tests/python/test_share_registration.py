import plistlib
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def plist(path):
    return plistlib.loads((ROOT / path).read_bytes())


class ShareRegistration(unittest.TestCase):
    def test_share_identity_and_container(self):
        app = plist("packaging/Info.plist")["CFBundleIdentifier"]
        share = plist("extension/share/Info.plist")["CFBundleIdentifier"]
        signed = plist("packaging/entitlements-share.plist")
        self.assertTrue(share.startswith(app + "."))
        self.assertEqual(signed["application-identifier"], share)
        groups = "com.apple.security.application-groups"
        for name in ("entitlements", "entitlements-deb"):
            parent = plist(f"packaging/{name}.plist")
            self.assertIn("group." + app, set(signed[groups]) & set(parent[groups]))

    def test_incoming_files_and_media(self):
        app = plist("packaging/Info.plist")
        types = {uti for entry in app["CFBundleDocumentTypes"] for uti in entry.get("LSItemContentTypes", [])}
        self.assertTrue({"public.data", "public.content", "public.image", "public.movie"} <= types)
        extension = plist("extension/share/Info.plist")["NSExtension"]
        self.assertEqual(extension["NSExtensionPointIdentifier"], "com.apple.share-services")
        rule = extension["NSExtensionAttributes"]["NSExtensionActivationRule"]
        for kind in ("File", "Image", "Movie"):
            self.assertEqual(rule[f"NSExtensionActivationSupports{kind}WithMaxCount"], 10)

    def test_outgoing_schemes(self):
        schemes = plist("packaging/Info.plist")["LSApplicationQueriesSchemes"]
        self.assertTrue({"filza", "photos-redirect"} <= set(schemes))
