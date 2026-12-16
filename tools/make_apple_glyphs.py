#!/usr/bin/env python3
"""rasterize the shared telegram ios glyphs with pillow, pdftocairo and rsvg-convert"""

import argparse
import json
import re
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
ASSETS = {
    "bookmark": "Instant View/Bookmark",
    "trending-sticker": "Item List/Icons/TrendingSticker",
    "chevronright": "Item List/DisclosureArrow",
    "checkdouble": "Chat/Context Menu/Read",
    "backspace": "Chat/Input/Media/EntityInputClearIcon",
    "cameraflip": "Chat/Input/Recording/SwitchCamera",
    "mappin": "Item List/Icons/Location",
    "sun": "Settings/WallpaperBrightnessMax",
    "megaphone": "Premium/Stars/PaidBroadcast",
    "heart": "Stories/InputLikeOn",
    "heartoutline": "Stories/InputLikeOff",
    "star": "Premium/PremiumStar",
    "stars": "Premium/Stars/StarSmall",
    "trashcan": "Chat/Context Menu/Delete",
    "profilemute": "Peer Info/ButtonMute",
    "profileunmute": "Peer Info/ButtonUnmute",
    "cake": "Item List/Icons/Cake",
    "qr": "Settings/QrButtonIcon",
    "bell": "Chat/Context Menu/Unmute",
    "eye": "Chat/Context Menu/Eye",
    "apps": "Item List/Icons/Icons",
    "fingerprint": "Settings/Menu/TouchId",
    "crop": "Media Editor/Crop",
    "adjust": "Media Editor/Adjustments",
    "rotate": "Media Editor/Rotate",
    "mirror": "Media Editor/Mirror",
    "appdevices": "Item List/Icons/Devices",
    "deviceandroid": "Settings/Devices/Android",
    "deviceiphone": "Settings/Devices/iPhone",
    "deviceipad": "Settings/Devices/iPad",
    "devicewindows": "Settings/Devices/Windows",
    "devicemac": "Settings/Devices/Mac",
    "devicedesktop": "Settings/Devices/Generic",
    "devicechrome": "Settings/Devices/Chrome",
    "deviceedge": "Settings/Devices/Edge",
    "devicefirefox": "Settings/Devices/Firefox",
    "deviceopera": "Settings/Devices/Opera",
    "devicesafari": "Settings/Devices/Safari",
    "deviceweb": "Location/OptionGlobeEurope",
    "filehq": "Item List/Icons/File",
    "spoiler": "Chat/Context Menu/EyeLocked",
    "ghost": "Premium/Stories/Stealth",
    "cameraplus": "Settings/SetAvatar",
    "blur": "Media Editor/ToolBlur",
    "pipette": "Media Editor/Eyedropper",
    "undo": "Media Editor/Undo",
    "microphoneslash": "Call/CallMuteButton",
    "playernote": "GlobalMusicPlayer/AlbumArtPlaceholder",
    "materiallyrics": "Chat/Context Menu/Caption",
    "speedveryslow": "Chat/Context Menu/Playspeed24",
    "copyphoto": "Chat/Context Menu/Copy",
    "folder-all": "Chat List/Filters/Chats",
    "folder-private": "Chat List/Filters/User",
    "folder-group": "Chat List/Filters/Group",
    "folder-channels": "Chat List/Filters/Channel",
    "folder-bots": "Chat List/Filters/Bot",
    "folder-unread": "Chat List/Filters/NewChats",
    "folder-unmuted": "Chat/Context Menu/Unmute",
    "folder-custom": "Item List/Icons/Folder",
    "folder-cat": "Chat/Input/Media/EntityInputEmojiIcon",
    "folder-book": "Instant View/Bookmark",
    "folder-money": "Item List/Icons/Balance",
    "folder-game": "Chat List/GameIcon",
    "folder-light": "Chat/Message/Lamp",
    "folder-like": "Chat/Context Menu/ThumbsUp",
    "folder-note": "Chat List/Search/Music",
    "folder-palette": "Item List/Icons/Gradient",
    "folder-travel": "Share/QrPlaneIcon",
    "folder-sport": "Item List/Icons/Flag",
    "folder-favorite": "Premium/PremiumStar",
    "folder-study": "Item List/Icons/Tips",
    "folder-airplane": "Chat/Context Menu/Telegram",
    "folder-crown": "Item List/Icons/Premium",
    "folder-flower": "Item List/Icons/Effect",
    "folder-home": "Location/HomeIcon",
    "folder-love": "Stories/InputLikeOn",
    "folder-mask": "Chat/Input/Media/EntityInputMasksIcon",
    "folder-party": "Item List/Icons/Gift",
    "folder-trade": "Item List/Icons/Stats",
    "folder-work": "Item List/Icons/Case",
    "folder-setup": "Item List/Icons/Checkbox",
    "profile-add": "Peer Info/ButtonAddMember",
    "profile-share": "Navigation/Share",
    "profile-message": "Peer Info/ButtonMessage",
    "profile-call": "Peer Info/ButtonCall",
    "profile-video": "Peer Info/ButtonVideo",
    "profile-mute": "Peer Info/ButtonMute",
    "profile-unmute": "Peer Info/ButtonUnmute",
    "setting-account": "Item List/Icons/Profile",
    "setting-chat": "Item List/Icons/Appearance",
    "setting-stickers": "Item List/Icons/Sticker",
    "setting-privacy": "Item List/Icons/Privacy",
    "setting-sounds": "Item List/Icons/Notifications",
    "setting-data": "Item List/Icons/Data",
    "setting-folders": "Item List/Icons/Folder",
    "setting-devices": "Item List/Icons/Devices",
    "setting-power": "Item List/Icons/PowerSaving",
    "setting-language": "Item List/Icons/Language",
    "setting-premium": "Item List/Icons/Premium",
    "setting-stars": "Item List/Icons/Stars",
    "setting-business": "Item List/Icons/Business",
    "setting-gift": "Item List/Icons/Gift",
    "setting-ask": "Item List/Icons/Support",
    "setting-faq": "Item List/Icons/Faq",
    "setting-features": "Item List/Icons/Tips",
    "setting-policy": "Item List/Icons/Flag",
}


# the list places these canvases directly, including the transparent insets
LIST_ICONS = {
    "qr-color": ("QrStudio/TabColor", 30),
    "qr-emoji": ("QrStudio/TabEmoji", 30),
    "qr-gift": ("QrStudio/TabGift", 30),

    "list-more": ("Chat List/NavigationMore", 30),
    "list-story": ("Chat List/AddStoryIcon", 30),
    "list-compose": ("Chat List/ComposeIcon", 30),
    "list-add": ("Chat List/AddIcon", 30),
    "list-group": ("Contact List/CreateGroupActionIcon", 30),
    "list-contact": ("Contact List/AddMemberIcon", 30),
    "list-channel": ("Contact List/CreateChannelActionIcon", 30),
    "list-sort": ("Navigation/Sort", 30),
    "list-search": ("Share/SearchBarSearchIcon", 14),
    "list-muted": ("Chat List/PeerMutedIcon", 24),
    "list-pin": ("Chat List/PeerPinnedIcon", 20),
    "list-mention": ("Chat List/MentionBadgeIcon", 20),
    "list-reaction": ("Chat List/ReactionsBadgeIcon", 20),
    "list-forward": ("Chat List/ForwardedIcon", 14),
}


def rasterize(imageset, scratch, *, crop=True):
    contents = json.loads((imageset / "Contents.json").read_text())
    candidates = [
        (entry.get("scale", ""), imageset / entry["filename"])
        for entry in contents["images"] if "filename" in entry
    ]
    _, artwork = max(candidates)
    if artwork.suffix.lower() == ".pdf":
        prefix = scratch / "glyph"
        subprocess.run(["pdftocairo", "-png", "-transp", "-singlefile", "-r", "288",
                        str(artwork), str(prefix)], check=True)
        artwork = prefix.with_suffix(".png")
    elif artwork.suffix.lower() == ".svg":
        output = scratch / "glyph.png"
        subprocess.run(["rsvg-convert", "--zoom", "4", "-o", str(output), str(artwork)], check=True)
        artwork = output
    with Image.open(artwork) as image:
        alpha = image.convert("RGBA").getchannel("A")
    bounds = alpha.getbbox()
    if not bounds:
        raise ValueError(f"{imageset.name} has no visible glyph")
    return alpha.crop(bounds) if crop else alpha


def delivery_failure(source, scratch):
    resources = source / "submodules/TelegramPresentationData/Sources/Resources/PresentationResourcesChat.swift"
    function = resources.read_text().split("func chatBubbleDeliveryFailedIcon", 1)[1]
    outline = re.search(r'drawSvgPath\(context, path: "([^"]+)"', function)[1]
    drawing = scratch / "delivery-failure.svg"
    drawing.write_text('<svg xmlns="http://www.w3.org/2000/svg" width="132" height="132" viewBox="0 0 66 66">'
                       '<path fill-rule="evenodd" d="M66 33 A33 33 0 1 1 0 33 A33 33 0 1 1 66 33 Z '
                       f'{outline}"/></svg>')
    output = scratch / "delivery-failure.png"
    subprocess.run(["rsvg-convert", "-o", str(output), str(drawing)], check=True)
    with Image.open(output) as image:
        return image.getchannel("A")


def save_mask(name, alpha, scale, suffix):
    profile = name.startswith("profile-")
    canvas = (24 if profile else 32) * scale
    factor = (18 if profile else 26) * scale / max(alpha.size)
    width, height = (max(1, round(dimension * factor)) for dimension in alpha.size)
    mask = alpha.resize((width, height), Image.Resampling.LANCZOS)
    image = Image.new("RGBA", (canvas, canvas))
    image.paste((255, 255, 255, 255), ((canvas - width) // 2, (canvas - height) // 2), mask)
    directory = ROOT / "resources/icons"
    prefix = "apple-" if profile else "apple-glyph-"
    image.save(directory / f"{prefix}{name}{suffix}.png", optimize=True)
    if name == "trashcan":
        # the horizontal lid of the upstream delete glyph ends at row nine on the 1x canvas
        split = 9 * scale
        lid = Image.new("RGBA", image.size)
        lid.paste(image.crop((0, 0, canvas, split)), (0, 0))
        lid.save(directory / f"apple-glyph-trashlid{suffix}.png", optimize=True)
        body = Image.new("RGBA", image.size)
        body.paste(image.crop((0, split, canvas, canvas)), (0, split))
        body.save(directory / f"apple-glyph-trashbody{suffix}.png", optimize=True)


def save_list_icons(catalog, scratch):
    for name, (source, side) in LIST_ICONS.items():
        alpha = rasterize(catalog / f"{source}.imageset", scratch, crop=False)
        if alpha.width != alpha.height:
            raise ValueError(f"{source} needs a square canvas")
        for scale, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
            size = (side * scale, side * scale)
            image = Image.new("RGBA", size, "white")
            image.putalpha(alpha.resize(size, Image.Resampling.LANCZOS))
            image.save(ROOT / "resources/icons" / f"apple-{name}{suffix}.png", optimize=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("telegram_ios", type=Path, help="telegram ios source checkout")
    args = parser.parse_args()
    catalog = args.telegram_ios / "submodules/TelegramUI/Images.xcassets"
    with TemporaryDirectory() as directory:
        scratch = Path(directory)
        save_list_icons(catalog, scratch)
        masks = {name: rasterize(catalog / f"{source}.imageset", scratch) for name, source in ASSETS.items()}
        masks["materialerror"] = delivery_failure(args.telegram_ios, scratch)
        for name, alpha in masks.items():
            for scale, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
                save_mask(name, alpha, scale, suffix)


if __name__ == "__main__":
    main()
