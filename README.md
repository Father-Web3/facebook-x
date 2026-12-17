<p align="center"><img src=".github/icon.png" width="128" height="128" alt=""></p>

<h1 align="center">Facebook X</h1>

<p align="center">A tweak for Facebook on iPhone. No ads, suggestions or Meta AI, stories you can watch privately, links from Messenger X that open at the post, and a safe mode that turns its changes off if Facebook keeps crashing.</p>

<p align="center">
  <a href="https://github.com/Father-Web3/facebook-x/releases/latest"><img src=".github/buttons/download.svg" height="44" alt="Download"></a>
  <a href="https://fatherlab.dev/#/app/facebook-x"><img src=".github/buttons/feather.svg" height="44" alt="Install with Feather"></a>
  <a href="https://fatherlab.dev"><img src=".github/buttons/website.svg" height="44" alt="fatherlab.dev"></a>
</p>

<p align="center">Version 2.0.2 · for Facebook 588.1.0 · iOS 15.1 or later · free and open source (GPL-3.0) · made by <a href="https://fatherlab.dev">Father Lab</a></p>

## What it does

- **Stays signed in** after you sign Facebook yourself, with the same sideload fix as Messenger X.
- **Just your feed.** Ads, and suggestions such as People You May Know, Pages You May Like, Groups You Should Join and promotions, take up no space. Ads are left out from between Reels and videos too.
- **Watch stories privately.** Watching someone's story doesn't add you to their viewer list. Stories you've watched can show as new again after Facebook reloads them.
- **No Meta AI.** No floating Meta AI button, no Meta AI in search, and no Meta AI pill or overlays on Reels and videos.
- **Made for Messenger X.** Reels and posts opened from Messenger X open at the post instead of on Home. With the notification helper, messages Messenger X already shows are taken out of Facebook's notifications.
- **Safe mode.** If Facebook crashes twice in a row while open, Facebook X turns off its feed, Reels, Meta AI and link changes until you switch them back on. Watching stories privately stays on.
- **Settings and diagnostics.** Press and hold the Menu tab (your profile picture) at the bottom right, or anywhere with two fingers.

Downloads, Reels speed, confirmations and Clean Links come back in the next versions.

## Install with Feather

1. Get your own copy of **Facebook 588.1.0** as a decrypted IPA. Facebook X is made for this exact version.
2. Download **FacebookX-2.0.2.zip** from [Releases](https://github.com/Father-Web3/facebook-x/releases/latest) or [fatherlab.dev](https://fatherlab.dev/downloads/FacebookX-2.0.2.zip) and unzip it.
3. In **Feather**, import the IPA, add **FacebookX.dylib** as a tweak, then sign and install.
4. Open Facebook and **press and hold the Menu tab** (your profile picture) at the bottom right to open Facebook X settings.

Feather adds tweaks to the app itself, not to its notification extension, so the notification
helper (`FacebookXNotify.dylib`) can't be added there. Without it, Facebook X still works, but Facebook may also notify you about Messenger messages. To include the helper, build
the IPA as shown below and sign that IPA in Feather. 

The same steps are on [fatherlab.dev](https://fatherlab.dev/#/app/facebook-x).

## Build

Use [Theos](https://theos.dev): on macOS with Xcode, or on Linux with an LLVM toolchain for iOS and
the iPhoneOS 16.5 SDK.

```bash
export THEOS=~/theos
make -C facebookx FINALPACKAGE=1
make -C facebookx-notify FINALPACKAGE=1
```

Then make the IPA from your own decrypted copy of Facebook:

```bash
cp tools/facebookx.example.json facebookx.json   # set "base" to your IPA
python3 -I tools/package_ipa.py facebookx.json
```

To use the ready-made libraries from Releases instead of building them, point each `"file"` in
the config at the downloaded `.dylib`. `tools/package_ipa.py` adds the libraries and one load
command each to your IPA and copies every other file byte for byte.

## How it works

- `facebookx/` builds `FacebookX.dylib`, loaded into Facebook. `facebookx-notify/` builds `FacebookXNotify.dylib`, loaded into Facebook's notification extension. `shared/` holds the code both use: hooks, symbol rebinding, the sideload fix, the settings screen and the diagnostics log.
- Hooks go only through Apple's Objective-C runtime (`shared/FLHook`) and dyld's symbol tables (`shared/FLRebind`). No Substrate, fishhook or other third-party code is used.
- **Sideload fix** (`shared/FLSideload`): Facebook's code asks for Meta's own keychain group (`T84QZS65DQ.platformFamily`) and app groups, which a re-signed app doesn't have. Keychain requests go to the app's default keychain group, because iOS only accepts a group the signature lists word for word, and a certificate entry like `TEAMID.*` is not one. Each of Meta's app groups becomes a folder of the same name inside the app group your certificate has, and Meta's app-group settings are stored there too.
- **Feed:** Facebook's own feed component is kept and only its content is swapped for an empty one, because Facebook stops if the component is missing.
- **Reels and videos:** Facebook's own no-ads check for Reels and video lists (`FBVideoHomeCSRDisableAdsVendValidator`) is switched on, so sponsored items are skipped and the next Reel takes their place.
- **Stories:** the report that tells Facebook you watched a story (`FBSnacksUnifiedSeenStateMutator`) isn't sent. The grey ring on your phone works as usual.
- **Meta AI:** Facebook's own checks for the floating button, search, pill and overlays are answered "no". Meta AI cards in the feed go with the feed cleanup.
- **Notifications:** Messenger messages that Facebook also notifies you about are handed back silently and removed.
- **Links:** `fb://facewebmodal/f?href=` links from Messenger X, and Meta's signed links, open at the post instead of on Home.
- **Safe mode:** two crashes in a row while open turn off the feed, Reels, Meta AI and link changes.

## Contact

Questions, bug reports or ideas: [owner@fatherlab.dev](mailto:owner@fatherlab.dev). You can also open an [issue](https://github.com/Father-Web3/facebook-x/issues), or join the [Telegram channel](https://t.me/+4e7oSEicu_xmYTdi) for updates and to get in touch.

## License

Copyright (C) 2026 Father Lab. Facebook X is free software under the
[GNU General Public License v3.0](LICENSE) (GPL-3.0-only): you can use, study, change and share it.
If you share a changed version, it has to stay under GPL-3.0 with its source code and keep the
copyright notices. The Father Lab name and icons aren't covered by the license; see
[NOTICE.md](NOTICE.md), which also has the trademark notes.
