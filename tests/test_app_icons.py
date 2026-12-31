import gzip
import json
import plistlib
import re
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from tools import make_apple_glyphs, make_assets


ROUNDED_LEGACY_SIDES = set(make_assets.LEGACY_ICON_SIDES) - set(make_assets.OPAQUE_ICON_SIDES)


class AppIconTests(unittest.TestCase):
    def test_launch_background_before_welcome_animation(self):
        root = Path(make_assets.ROOT)
        make_assets.check_launch_plist(root / "packaging/Info.plist")
        for stem, scales, width, height, _, orientations in make_assets.LAUNCH_IMAGES:
            if orientations[0] == "Landscape":
                width, height = height, width
            for scale in scales:
                suffix = f"@{scale}x" if scale > 1 else ""
                path = root / "resources/launch" / f"{stem}{suffix}.png"
                with self.subTest(path=path.name), Image.open(path) as image:
                    self.assertEqual(image.size, (width * scale, height * scale))
                    self.assertEqual(image.convert("RGBA").getcolors(1), [(image.width * image.height, (0, 0, 0, 255))])

    def test_scan_qr_mask(self):
        for scale, suffix in enumerate(("", "@2x", "@3x"), 1):
            path = Path(make_assets.ROOT) / "resources/icons" / f"symbol_scanqr{suffix}.png"
            with self.subTest(path=path.name), Image.open(path) as image:
                self.assertEqual(image.size, (24 * scale, 24 * scale))
                self.assertEqual(image.getchannel("A").getextrema(), (0, 255))

    def test_apple_symbols_have_visible_masks_at_every_scale(self):
        root = Path(make_assets.ROOT)
        shared = root / "app/ui/shared"
        header = (shared / "exteria_symbol.h").read_text().split("} ExteriaSymbol")[0]
        implementation = (shared / "exteria_symbol.m").read_text()
        mapping = implementation.split("static NSString *ExteriaAppleSymbolMaskName", 1)[1].split("\n}", 1)[0]
        declared = set(re.findall(r"(ExteriaSymbol\w+)[,\n]", header))
        mapped = set(re.findall(r"case (ExteriaSymbol\w+):", mapping))
        self.assertEqual(mapped, declared)
        names = set(re.findall(r'@"(apple-[\w-]+)"', mapping))
        names.add("apple-glyph-trashbody")
        folders = (shared / "exteria_folder_icon.m").read_text().split("UIImage *ExteriaFolderIconImage", 1)[0]
        names.update("apple-glyph-folder-" + name for name in re.findall(r'@"([a-z]+)"', folders))
        for name in sorted(names):
            for suffix in ("", "@2x", "@3x"):
                path = root / "resources/icons" / (name + suffix + ".png")
                with self.subTest(path=path.name), Image.open(path) as icon:
                    self.assertIsNotNone(icon.convert("RGBA").getchannel("A").getbbox())

    def test_apple_news_and_impression_assets(self):
        resources = Path(make_assets.ROOT) / "resources"
        for scale, suffix in enumerate(("", "@2x", "@3x"), 1):
            with Image.open(resources / "icons" / f"tab-news{suffix}.png") as icon:
                self.assertEqual(icon.size, (30 * scale, 30 * scale))
            with Image.open(resources / "icons" / f"apple-impression{suffix}.png") as eye:
                self.assertGreater(eye.width, eye.height)
                self.assertIsNotNone(eye.convert("RGBA").getchannel("A").getbbox())
        for theme in ("day", "night"):
            with gzip.open(resources / "animations" / f"apple-tab-news-{theme}.tgs") as source:
                motion = json.load(source)
            self.assertEqual((motion["w"], motion["h"]), (512, 512))
            self.assertEqual(motion["op"] - motion["ip"], 42)

    def test_apple_list_icons_keep_their_source_canvas(self):
        root = Path(make_assets.ROOT)
        icons = root / "resources/icons"
        for name, (_, side) in make_apple_glyphs.LIST_ICONS.items():
            for scale, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
                path = icons / f"apple-{name}{suffix}.png"
                with self.subTest(path=path.name), Image.open(path) as icon:
                    self.assertEqual(icon.size, (side * scale, side * scale))
                    low, high = icon.getchannel("A").getextrema()
                    self.assertEqual(low, 0)
                    self.assertGreaterEqual(high, 240)

    def test_apple_profile_actions_share_an_ink_size(self):
        icons = Path(make_assets.ROOT) / "resources/icons"
        for action in ("message", "call", "video", "mute", "unmute", "add", "share"):
            for scale, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
                path = icons / f"apple-profile-{action}{suffix}.png"
                with self.subTest(path=path.name), Image.open(path) as icon:
                    self.assertEqual(icon.size, (24 * scale, 24 * scale))
                    left, top, right, bottom = icon.getchannel("A").getbbox()
                    self.assertLessEqual(abs(max(right - left, bottom - top) - 18 * scale), 1)
                    self.assertLessEqual(abs(left + right - icon.width), 1)
                    self.assertLessEqual(abs(top + bottom - icon.height), 1)

    def test_deb_icons_round_every_primary_size(self):
        root = Path(make_assets.ROOT)
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_deb_icons(root / "resources/icons", directory)
            for name, side in make_assets.deb_icon_files():
                with self.subTest(name=name):
                    path = Path(directory) / name
                    self.assert_launcher_icon(path, side, side not in make_assets.OPAQUE_ICON_SIDES)
                    self.assertEqual(path.read_bytes(), (root / "resources/deb-icons" / name).read_bytes())

    def test_deb_icons_of_the_old_home_screen_carry_the_gloss(self):
        root = Path(make_assets.ROOT)
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_deb_icons(root / "resources/icons", directory)
            for name, side in make_assets.deb_icon_files():
                with self.subTest(name=name), Image.open(Path(directory) / name) as icon, Image.open(root / "resources/icons" / name) as original:
                    top = (side // 2, side // 8)
                    before, after = original.convert("RGB").getpixel(top), icon.convert("RGB").getpixel(top)
                    if side in make_assets.LEGACY_ICON_SIDES:
                        # the highlight lightens the upper half and leaves the corners as they were
                        self.assertGreater(sum(after), sum(before))
                        if side in ROUNDED_LEGACY_SIDES:
                            self.assertEqual(icon.getpixel((0, 0))[3], 0)
                        else:
                            self.assertEqual(icon.mode, "RGB")
                    else:
                        self.assertEqual(after, before)

    def test_flat_deb_icons_are_the_glossed_ones_without_the_highlight(self):
        root = Path(make_assets.ROOT)
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_flat_deb_icons(root / "resources/icons", directory)
            names = sorted(path.name for path in Path(directory).iterdir())
            expected = sorted(name for name, side in make_assets.deb_icon_files() if side in make_assets.LEGACY_ICON_SIDES)
            self.assertEqual(names, expected)
            for name, side in make_assets.deb_icon_files():
                if side not in make_assets.LEGACY_ICON_SIDES:
                    continue
                with self.subTest(name=name), Image.open(Path(directory) / name) as flat, Image.open(root / "resources/deb-icons" / name) as glossed:
                    self.assertEqual(flat.size, (side, side))
                    top = (side // 2, side // 8)
                    self.assertLess(sum(flat.convert("RGB").getpixel(top)), sum(glossed.convert("RGB").getpixel(top)))

    def assert_launcher_icon(self, path, side=None, rounded=False):
        with Image.open(path) as icon:
            self.assertEqual(icon.format, "PNG")
            self.assertEqual(icon.mode, "RGBA" if rounded else "RGB", str(path))
            if rounded:
                self.assertEqual(icon.getpixel((0, 0))[3], 0, str(path))
                self.assertEqual(icon.getpixel((icon.width // 2, icon.height // 2))[3], 255, str(path))
            else:
                self.assertNotIn("transparency", icon.info, str(path))
            self.assertEqual(icon.width, icon.height, str(path))
            if side is not None:
                self.assertEqual(icon.size, (side, side), str(path))

    def test_primary_generator_rounds_legacy_sizes(self):
        rgb = np.full((make_assets.MASTER, make_assets.MASTER, 3), (41, 79, 113), dtype=np.uint8)
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_icons(rgb, directory)
            for name, side in make_assets.APP_ICONS.items():
                with self.subTest(name=name):
                    path = Path(directory) / name
                    rounded = side in ROUNDED_LEGACY_SIDES
                    self.assert_launcher_icon(path, side, rounded)
                    with Image.open(path) as icon:
                        self.assertEqual(icon.getpixel((side // 2, side // 2))[:3], (41, 79, 113))

    def test_alternate_generator_rounds_legacy_sizes(self):
        with tempfile.TemporaryDirectory() as directory:
            res = Path(directory) / "res"
            (res / "drawable").mkdir(parents=True)
            (res / "drawable-xxxhdpi").mkdir()
            for name in make_assets.ALTERNATE_ICONS:
                (res / "drawable" / (name + "_icon_background.xml")).write_text(
                    '<vector xmlns:android="http://schemas.android.com/apk/res/android">'
                    '<path android:fillColor="#294f71"/></vector>'
                )
                Image.new("RGBA", (48, 48), (200, 100, 80, 128)).save(
                    res / "drawable-xxxhdpi" / (name + "_icon_foreground.png")
                )
            out = Path(directory) / "icons"
            make_assets.build_alternate_icons(str(res), str(out))
            for name in make_assets.ALTERNATE_ICONS:
                for suffix, side in make_assets.ALTERNATE_ICON_SIZES:
                    with self.subTest(name=name, suffix=suffix):
                        self.assert_launcher_icon(out / (name.capitalize() + suffix + ".png"), side, side in ROUNDED_LEGACY_SIDES)

    def test_primary_icon_is_prerendered(self):
        root = Path(make_assets.ROOT)
        with (root / "packaging/Info.plist").open("rb") as handle:
            plist = plistlib.load(handle)
        # the 57, 114, 72 and 144 files carry their own corners; springboard of ios 5 and 6 masks an icon not marked pre-rendered, and the mask is
        # missing for an app installed from an ipa, which left a square icon
        self.assertTrue(plist["UIPrerenderedIcon"])
        for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
            self.assertTrue(plist[key]["CFBundlePrimaryIcon"]["UIPrerenderedIcon"])

    def test_alternate_icons_are_prerendered(self):
        root = Path(make_assets.ROOT)
        with (root / "packaging/Info.plist").open("rb") as handle:
            plist = plistlib.load(handle)
        # the home screen of ios 5 and 6 neither masks nor glosses the icon of an app in /Applications, so the legacy size files of an alternate icon
        # carry their corners and the plist says so; the primary icon is set the same way when an alternate one is chosen
        for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
            for name, icon in plist[key]["CFBundleAlternateIcons"].items():
                with self.subTest(key=key, name=name):
                    self.assertTrue(icon["UIPrerenderedIcon"])

    def test_senkogram_generator(self):
        source = Path(make_assets.ROOT) / "resources/icons/source/senkogram.png"
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_senkogram_icons(source, directory)
            for suffix, side in make_assets.ALTERNATE_ICON_SIZES:
                self.assert_launcher_icon(Path(directory) / ("SenkoGram" + suffix + ".png"), side, side in ROUNDED_LEGACY_SIDES)
            for suffix, side in make_assets.SPLASH_SIDES:
                self.assert_launcher_icon(Path(directory) / ("splash_senkogram" + suffix + ".png"), side, True)

    def test_telegram_generator(self):
        source = Path(make_assets.ROOT) / "resources/icons/source/telegram.png"
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_image_icons(source, "Telegram", directory)
            for suffix, side in make_assets.ALTERNATE_ICON_SIZES:
                self.assert_launcher_icon(Path(directory) / ("Telegram" + suffix + ".png"), side, side in ROUNDED_LEGACY_SIDES)
            for suffix, side in make_assets.SPLASH_SIDES:
                self.assert_launcher_icon(Path(directory) / ("splash_telegram" + suffix + ".png"), side, True)

    def test_meowgram_uses_the_same_master_for_launcher_and_splash(self):
        root = Path(make_assets.ROOT)
        icons = root / "resources/icons"
        plist = plistlib.loads((root / "packaging/Info.plist").read_bytes())
        names = set()
        for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
            alternate = plist[key]["CFBundleAlternateIcons"]["MeowGram"]
            self.assertTrue(alternate["UIPrerenderedIcon"])
            names.update(alternate["CFBundleIconFiles"])
        sizes = {"MeowGram" + suffix + ".png": side for suffix, side in make_assets.ALTERNATE_ICON_SIZES}
        self.assertEqual(names, sizes.keys())
        with tempfile.TemporaryDirectory() as directory:
            make_assets.build_image_icons(icons / "source/meowgram.png", "MeowGram", directory)
            for path in Path(directory).iterdir():
                with self.subTest(name=path.name):
                    self.assertEqual(path.read_bytes(), (icons / path.name).read_bytes())
            for name, side in sizes.items():
                with self.subTest(name=name), Image.open(icons / name) as icon:
                    legacy = side in make_assets.LEGACY_ICON_SIDES
                    rounded = side not in make_assets.OPAQUE_ICON_SIDES
                    self.assert_launcher_icon(icons / name, side, legacy and rounded)
                    deb = root / "resources/deb-icons" / name
                    self.assert_launcher_icon(deb, side, rounded)
                    with Image.open(deb) as image:
                        expected = make_assets.glossed_icon(icon, side) if legacy else make_assets.legacy_icon(icon, side, force=True)
                        self.assertEqual(image.tobytes(), expected.tobytes())
                    if legacy:
                        flat = root / "resources/deb-icons-flat" / name
                        self.assert_launcher_icon(flat, side, rounded)
                        with Image.open(flat) as image:
                            self.assertEqual(image.tobytes(), make_assets.legacy_icon(icon, side, force=True).tobytes())

    def test_every_plist_icon_has_expected_shape(self):
        root = Path(make_assets.ROOT)
        with (root / "packaging/Info.plist").open("rb") as handle:
            plist = plistlib.load(handle)

        def icon_files(entry):
            if isinstance(entry, dict):
                for key, value in entry.items():
                    if key == "CFBundleIconFiles":
                        yield from value
                    else:
                        yield from icon_files(value)

        names = set(icon_files(plist))
        self.assertTrue(names)
        for name in sorted(names):
            with self.subTest(name=name):
                path = root / "resources/icons" / name
                with Image.open(path) as icon:
                    rounded = icon.width in ROUNDED_LEGACY_SIDES
                self.assert_launcher_icon(path, rounded=rounded)


if __name__ == "__main__":
    unittest.main()
