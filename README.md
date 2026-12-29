# Hop

A fast, keyboard-driven launcher and folder browser for macOS, written in Swift with no dependencies.

- Open apps by partial name or initials
- Search file and folder names in your home folder, and browse folders
- Pin folders, and float one above your other windows
- Do math, open web addresses, search Google, run a few Mac commands
- Six themes, three of them on Liquid Glass (macOS 26; a blur on earlier versions)

## Background

reviving an old macbook and was upset at how slow the spotlight search was. didn't feel like getting raycast so spun up something minimal that is focused on my habits

## Build

Needs macOS 14 or later and Apple's Command Line Tools with the macOS 26 SDK. Xcode is not required.

```bash
./build.sh
open Hop.app
```

Hop lives in the menu bar. It isn't signed with a developer certificate, so macOS may ask again for folder
permissions after a rebuild.

## Shortcuts

| Keys | Action |
|---|---|
| ⌥Space | Open Hop (changeable in settings) |
| Return | Open, or step into a folder |
| Tab / ⇧Tab | Browse the result's folder / go up |
| ⌘P | Pin or unpin the folder |
| ⌘1 to ⌘9 | Open a pinned folder |
| ⌘O | Switch between the launcher and the floating panel |
| ⌘T | Open the folder in your terminal |
| ⌘E | Open the folder in an app you choose |
| ⌘Return | Show in Finder |
| ⇧⌘C | Copy the path |
| ⌘, | Settings |

Start a search with a space to find only files, or type a path such as `~/code/` to go there.

## Development

```bash
swift run CoreChecks                    # matching, calculator and file index checks
swift build -c release
.build/release/Hop --self-test          # drives the real windows by keyboard and mouse
```

`Sources/LauncherCore` holds the logic with no UI, `Sources/Hop` is the app, and `Sources/Hop/Theme.swift` defines the
themes. Lock Screen uses a private macOS function, so a future macOS update could break it.

## License

[MIT](LICENSE)
