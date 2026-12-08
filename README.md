# Shared editable messages for Telegram iOS (prototype)

A small patch to the official Telegram iOS client. With it, two people can edit the same text message, and an **Edit History** page lists every version: who saved it, when, and what changed. All UI is Telegram's own: the stock bubble, long-press menu and edit panel, and an Edit History page built from the same parts as a channel's Recent Actions log.

## Videos

- [`Media/demo.mp4`](Media/demo.mp4): the 29-second submission cut (1080×1350, 60 fps, silent). Ann (left phone) sends "Dinner tonight at 6 PM.", Bob (right phone) uses **Edit shared notice** to change it to 7 PM, both phones show the edit, and Ann opens **Edit History** showing her original, Bob's 6 → 7 change and the previous version.
- [`Media/walkthrough.mp4`](Media/walkthrough.mp4): the full walkthrough (about 2 min 10 s, 1920×1920, captioned). It adds a second edit, a rejected stale edit, a long version that scrolls and an app restart.

## Contents

| Path | What it is |
|---|---|
| [`patches/telegram-ios-4334a025-shared-messages.patch`](patches/telegram-ios-4334a025-shared-messages.patch) | The patch: 10 files, 532 lines added, 10 removed |
| [`Sources/`](Sources/) | Full copies of the 10 patched files at their upstream paths, for reading without applying the patch |
| [`Media/`](Media/) | The two videos above |

## Upstream base

- Repository: https://github.com/TelegramMessenger/Telegram-iOS
- Commit: `4334a025cfdfcbf10ed5d98d5f07914797e7c19f` (2026-11-30, "Merge branch 'master' into beta")

## Apply the patch

From the folder that contains this README:

```sh
PATCH="$PWD/patches/telegram-ios-4334a025-shared-messages.patch"
git clone https://github.com/TelegramMessenger/Telegram-iOS.git telegram-ios-shared
cd telegram-ios-shared
git checkout 4334a025cfdfcbf10ed5d98d5f07914797e7c19f
git submodule update --init --recursive
git apply --check "$PATCH"
git apply "$PATCH"
```

After `git apply`, the 10 changed files match the copies in `Sources/`. Build the app for the iOS Simulator by following Telegram-iOS's own build instructions, then launch it with the `--local-dinner-demo` argument.

## Scope

This is a local prototype, not a server feature.

- **Simulator only, behind a flag.** Demo mode is compiled only for the simulator (`targetEnvironment(simulator)`) and turns on only with `--local-dinner-demo`. Without the flag the app is stock Telegram.
- **Local data.** Ann and Bob are two fictional accounts stored on the simulator. Versions are kept in a local JSON journal and copied into each account's local database. No Telegram account, login, server change or network service is used; the demo accounts point at a closed loopback proxy, so the header shows "connecting…".
- **Conflict check.** A save must name the version it was based on, and a save based on an older version is refused. The lock covers one app process only.
- **One shared notice.** One plain-text notice per installation is supported. Replies, media, formatting and other chats go through Telegram's normal send path.
- **Dual-phone recording.** `Media/demo.mp4` shows Ann and Bob on two simulators. The patch has no network sync, so for that recording a local helper copied the journal file between the two simulators and refreshed the app in-process. This helper is not part of the patch, and it does not represent online or cross-device sync.
- **English only.** The Edit History strings are not in Telegram's localization files.

## License

Telegram iOS is licensed under GPL v2 or later. The patch and the files in `Sources/` are derived from it and carry the same license.
