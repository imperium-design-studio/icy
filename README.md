# Icy

Icy is a menu bar manager for macOS 27, rebuilt from scratch with the
feature set of [Ice](https://github.com/jordanbaird/Ice). It hides menu bar
items in sections, shows them on demand, remembers where every item goes,
and can restyle the menu bar.

Icy isn't distributed. You build it from this repository.

## Requirements

- macOS 27 (Golden Gate)
- Xcode 27 or the Swift 6.2+ toolchain that ships with it

## Build and run

```sh
Scripts/build-app.sh            # release build into build/Icy.app
open build/Icy.app
```

Set `ICY_SIGN_IDENTITY` to a code signing identity first (see
`security find-identity -v -p codesigning`). A stable identity keeps the
Accessibility and Screen Recording grants across rebuilds; without one the
app is signed ad hoc and macOS asks again after every build.

To work in Xcode, either open `Package.swift` directly, or run
[`xcodegen`](https://github.com/yonaskolb/XcodeGen) to generate an app
project from `project.yml` and set your signing team.

The platform-independent logic in `IcyCore` (settings and migrations, the
layout planner, fuzzy search, hotkey validation) builds and tests on Linux
too:

```sh
swift test
```

## Permissions

- **Accessibility** (required): finds which app owns each item, moves
  items and opens their menus.
- **Screen Recording** (optional): pictures of items in the Ice Bar, search
  and the layout editor. Without it Icy runs in a limited mode.

Icy makes no network connections and collects nothing.

## Layout

| Path | What lives there |
| --- | --- |
| `Sources/IcyCore` | Settings document and migrations, saved layout and the move planner, fuzzy matcher, key combinations, spacing math |
| `Sources/Icy/Platform` | The only place private WindowServer calls are declared, plus Accessibility, screen capture and event tap wrappers |
| `Sources/Icy/MenuBar` | Icy's status items (icon and dividers) and section show/hide |
| `Sources/Icy/Items` | Item discovery, owner lookup, the mover, temporary show, layout persistence, item images |
| `Sources/Icy/Events` | Show on click/hover/scroll, Command-drag, rehide strategies |
| `Sources/Icy/IceBar`, `Search` | The Ice Bar and the search panel |
| `Sources/Icy/Appearance` | Menu bar overlay panels and the appearance editor |
| `Sources/Icy/Settings` | Settings window panes |

## Status

Every P0 feature in the spec is implemented. See the pull request that
added them for the feature-by-feature list and what still needs testing
on real hardware.
