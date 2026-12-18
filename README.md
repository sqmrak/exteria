# exteria

<p align="center">
  <img src="docs/banner.png" alt="exteria">
</p>

<p align="center"><b>native telegram for old iphones and ipads: ios 5 and up, calls with video, stories, folders, its own vpn</b></p>

> [!NOTE]
> the ipa is signed with ldid, so it installs on a jailbroken device.

## devices

- armv7: ios 5 and later
- arm64: ios 7 and later
- iphone and ipad, one binary with both slices

## features

- chats, folders, archive, stories, polls, reactions, custom emoji
- pull down from the top of the main chats list in the modern or apple theme to open the archive
- reactions use the icons and animations of the server: still icons on the chips, a pop in the picker, a burst when one is put on a message. a free account keeps one reaction per message, Premium up to the limit the server names (3)
- stickers: static, animated and video
- voice notes, round videos, gifs, files, albums, flac music
- location picker and nearby places, OpenStreetMap previews
- calls: voice and video (vp8); voice chats of groups and channels, audio only
- translator: telegram, services and ai
- passcode lock, several accounts, login by phone or qr
- session files (`session-N.bin`) are sealed with chacha20-poly1305 under a random device key, kept in the keychain (this device only, after first unlock) or, where the keychain refuses the app, in `Application Support/Exteria/session-key`. files from older builds are sealed on first read. restoring a backup onto another device signs the account out, since the key does not travel
- keeps deleted and edited messages on the phone, if you ask for it
- ayumoments: optional copies of protected messages and available view-once media, sent as new messages
- modern, apple, and classic themes. apple has day and night palettes, telegram ios wallpapers and its own composer and profile layouts. apple surfaces use system blur on ios 8 and later and can be made opaque in chat settings. classic has the glossy ios 5 and 6 style (ios 5 to 10)
- `.tgios-theme` files in the modern look
- in-app browser for web links, a sheet that slides up and is pulled down to close
- a font file of your own (`.ttf` or `.otf`) for the whole app, in chat settings
- plugins, power saver, local notifications
- russian, english

## themes

open a `.tgios-theme` file in Exteria, or copy it to Documents and choose it in chat settings. a `t.me/addtheme/<slug>` link works too. the preview shows both bubbles before applying.

- limits: 256 KiB, 512 values, 16 nesting levels
- colors reach the lists, bars, search, tabs, chat input and bubbles; missing values use the Exteria palette
- gradients of up to four colors are drawn static; wallpaper slugs, patterns and motion are not reproduced
- classic has its own palette

## shiro

the vpn of the app and of no other app: a wireguard tunnel to cloudflare warp inside the process.

- the button is in the chat list
- only telegram links and the udp of calls go through it, ipv4 only
- with the vpn on, connections wait for the tunnel and never fall back to the direct path
- the warp account is made on the first start over tls checked against `resources/shiro/roots.pem`

## browser

web links open in exteria, the system browser, or an installed chrome, firefox or brave, as chosen in the main settings. telegram links stay in the app. youtube track and playlist links (watch, playlist, shorts, live, embed, youtu.be) open in rewind when it is installed, whatever browser is chosen.

## proxy

add a `tg://proxy`, `tg://socks`, `t.me/proxy` or `t.me/socks` link on the welcome screen or in proxy, from the chats menu or more settings.

- mtproto: plain, `dd` and `ee` secrets; socks5: username and password
- up to 64 links, kept in the keychain or in `Application Support/Exteria/proxy-link`
- telegram connections use the proxy, through shiro when it is on; calls and web pages do not
- tg ws proxy and tcp fallback are on by default and can be changed in proxy. with direct routing, chats start at `kwsN.web.telegram.org/apiws` and media at `kwsN-1.web.telegram.org/apiws`. each tries the other host, then the dc address with the same tls names. the websocket test checks the tls connection and upgrade on dc 2

## plugins

python plugins in the exteraGram format (`.plugin` or `.py`) in `Documents/Plugins`, listed in settings. the app runs cpython 3.11 and the sdk of [exteraless](https://github.com/exteraless/exteraless) over a small host. a plugin runs after the person turns it on and has seen the permissions it needs. the switch is tied to the sha-256 of the file, and three failed calls in a row switch it off. a tap on a running plugin opens the page of settings it builds.

- works: `BasePlugin`, hooks for sent messages and for new ones, a page of settings from `create_settings()`, dialogs and notices, android views in an overlay, https, the standard library
- does not work: request hooks of tl, `org.telegram.*` and `android.*` classes outside the shim, `fork`, `subprocess`. such a plugin is listed and fails on import with the class it lacks
- a plugin runs inside the app with the rights of the app, a permission is shown to the person and is not a wall

the host is `core/pyhost`, the python side is `python/shim` and `third_party/exteraless`, the hooks into the chat are `app/platform/exteria_plugins.m`.

## for developers

- [CONTRIBUTORS.md](CONTRIBUTORS.md): build, test, layout, the c core, device install
- [docs/languages.md](docs/languages.md): add a language, from a `.strings` file or built into the app
- [docs/plugins.md](docs/plugins.md): write and port a python plugin

## build

```bash
make test
bash scripts/build_sticker_codecs.sh
meow build
```

built with [meow](https://github.com/sqmrak/meow), see `meow.toml`. needs `EXTERIA_TC EXTERIA_SDK_V7 EXTERIA_SDK_V64 EXTERIA_OPENSSL_V7 EXTERIA_OPENSSL_V64 EXTERIA_VIDEO_V7 EXTERIA_VIDEO_V64 EXTERIA_PYTHON_V7 EXTERIA_PYTHON_V64 EXTERIA_PYTHON_BUNDLE`, optional `EXTERIA_CRT_V7` (the `crt1.3.1.o` of the armv7 sdk when left out) and `MEOW_LDID` (the ldid of the toolchain when left out). api id and hash come from `local/credentials.env` (`EXTERIA_API_ID`, `EXTERIA_API_HASH`). output: `build/ios/Exteria-v<version>.ipa`, its `.sha256` and `build/ios/Exteria-v<version>.deb`.

For a quick test IPA with both armv7 and arm64:

```bash
meow build ipa-minimal
```

This writes `build/ios/Exteria-v<version>-minimal.ipa`. Set the same toolchain, SDK, OpenSSL and Telegram API variables as above. Skip `scripts/build_python.sh` and `scripts/build_sticker_codecs.sh` and leave `EXTERIA_PYTHON_*` and `EXTERIA_VIDEO_*` unset. Python plugins, WebM video stickers, VP8 video calls and the FFmpeg FLAC fallback are unavailable in this build.

- `meow build livecontainer`: builds `build/ios/Exteria-v<version>-livecontainer.ipa` with thin arm64 binaries for the app and share extension, for import and signing in LiveContainer
- `meow doctor`: the toolchain and sdks meow found
- `meow build check-symbols`: imports of the armv7 slice against the ios 5 runtime, needs `EXTERIA_SDK_V5`
- `meow build check-compat`: calls newer than ios 5.0 in the ios 6.1 headers, needs `EXTERIA_SDK_V6`
- `make test-video`: video decoders under asan and ubsan, needs ffmpeg libraries, pkg-config and libvpx
- video stickers and calls link static ffmpeg and libvpx: set `EXTERIA_FFMPEG_SOURCE`, `EXTERIA_LIBVPX_SOURCE`, `EXTERIA_VIDEO_V7` and `EXTERIA_VIDEO_V64`, see `resources/licenses/video_stickers.txt`

## install

```bash
meow install --host <device-ip> --legacy build/ios/Exteria-v<version>.deb
```

the postinst of the deb copies the bundle to `/Applications` on a rootful system, makes `mobile:wheel` the owner (or the app cannot change its own icon on ios 6) and runs `uicache`.

on ios 5 and 6 an app in `/Applications` gets no banners, no notification center entry and no settings row, because springboard gives notification settings to user apps only. the postinst runs `/Applications/Exteria.app/Exteria --system-notifications on` for that, and the postrm takes it back with `off`. it adds the `SBInternalAppTag` to the bundle's `Info.plist` and sets `SBShowInternalApps` in the springboard preferences (without it the icon of an internal app is hidden). the in-app update runs it again after it replaces the files. an ipa installed as a user app (ipainstaller, appsync) and the rootless `/var/jb` install need nothing, and ios 7 and later are left alone by the command.

## updates

on start the app asks `api.github.com` for the latest release and shows a notice when its tag is newer. a release needs `Exteria-v<version>.ipa` and `Exteria-v<version>.ipa.sha256`, the tag is `v<version>`.

- the update replaces the files of the running bundle on a writable jailbreak install in `/Applications`, `/var/jb/Applications` or the user app folder `/var/containers/Bundle/Application` (an ipa installed with ldid keeps the entitlement that allows the write; an apple-signed install does not, and its write probe fails); before ios 7.1 a user app it cannot write goes to installd: with AppSync Unified installed, the checked ipa and a manifest are served on `127.0.0.1` for as long as the app has background time, `itms-services` opens the manifest, the system asks, installs over the app and closes it. other installs open the release page
- on ios 7.1 and later an unwritable user app opens the download instead: installd requires an https manifest and the local server cannot provide a trusted one
- the ipa must match its digest, or nothing is installed
- limits: 128 MiB, 4096 entries, four https redirects to github hosts

## paths

- accounts: `Library/Application Support/Exteria/exteria-<id>.db`
- warp account: `Library/Application Support/Exteria/shiro.account`
- crash log: `/var/mobile/Library/Caches/exteria-crash.log`
- call trace: `/var/mobile/Documents/exteria-call-trace.log`
- frame log: `Library/Caches/exteria-perf.log`, on with `defaults write com.sqmrak.exteria exteria.perf -bool YES`

to resolve app frames in a copied crash log, use the executable of the exact reported build and architecture (needs `llvm-objdump` and `llvm-addr2line`):

```bash
python3 scripts/symbolicate_crash.py crash.log /path/to/Exteria --arch armv7
```

## license

[exteria license](LICENSE). rights already granted under [gpl v3](LICENSE.gpl-3.0) remain in effect. the emoji pack is apple artwork and is not licensed for redistribution, see `resources/emoji/NOTICE.txt`. fonts, codecs and sounds keep their licenses in `resources/licenses` and `resources/fonts`.
