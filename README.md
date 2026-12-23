<p align="center">
  <img src="docs/icon.png" width="128" alt="DockPinned icon">
</p>

<h1 align="center">DockPinned</h1>

<p align="center">
  <b>Keep the macOS Dock on the display you choose.</b><br>
  It remembers your choice for every set of monitors, and uses practically no CPU.
</p>

<p align="center">
  <a href="https://github.com/KarolR2001/DockPinned/actions/workflows/ci.yml"><img src="https://github.com/KarolR2001/DockPinned/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-3F506E" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-3F506E" alt="MIT license"></a>
</p>

With several displays, the Dock jumps to whichever screen your pointer touches at the bottom. macOS has no setting to stop that, short of giving up separate Spaces on each display. DockPinned is a tiny menu bar app that does just this one thing.

## Features

- **Stays put.** Moving the pointer, or dragging a file, to the bottom of another display no longer drags the Dock along.
- **Remembers each setup.** Office, home, lid closed: every set of displays has its own choice. A new set is asked about once.
- **Brings the Dock back** after you reconnect displays, wake the Mac or the Dock restarts.
- **Works with automatic hiding** of the Dock, too.
- **Lets you override it.** Hold <kbd>⌥ Option</kbd> while pushing against the bottom edge to move the Dock on purpose. The new display is remembered.
- **Sleeps when there is nothing to do.** With a single display it switches itself off.
- **Recovers by itself** from a crash or a freeze when *Launch at Login* is on.
- **Private.** No network access, no analytics, no dependencies.
- Follows the system language: English and Polish so far.

## Install

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). Xcode itself is not required.

```sh
git clone https://github.com/KarolR2001/DockPinned.git
cd DockPinned
./install.sh
```

The script builds the app on your Mac, puts it in `~/Applications` and starts it. Then:

1. Allow **DockPinned** in *System Settings → Privacy & Security → Accessibility*. It needs this to hold the pointer back at the edge.
2. Choose a display when it asks.
3. Turn on **Launch at Login** in its menu.

**To update,** run `git pull && ./install.sh`. macOS then asks for the permission again, because it is tied to the exact build. To avoid that, run `./scripts/create-certificate.sh` once: it creates a local signing certificate that keeps the permission across updates.

**To uninstall,** run `./uninstall.sh`.

## How it works

The Dock moves when the pointer rests against the bottom edge of a display for about 0.3 s. DockPinned keeps the pointer a few points above that edge on every display except the chosen one.

Watching every mouse movement would be wasteful. Instead, invisible 4-point strips lie along the protected edges, and macOS wakes the app only when the pointer enters one. Only then does it start correcting the pointer, and it stops once the pointer is 60 points away. Parts of an edge that lead down to another display stay open.

macOS offers no way to move the Dock from code. When it ends up on the wrong display, DockPinned waits until the mouse has been still for a second, pushes the pointer against the right edge for a moment and puts it back.

| Situation | Cost (Apple M4, macOS 27) |
|---|---|
| Mouse at rest or moving normally | about 0% CPU |
| Pushing against a protected edge | about 2% of one core |
| Dragging | about 2% of one core |
| Memory | about 15 MB, 21 MB after opening the menu |

## Good to know

- The bottom 4–6 points of the other displays cannot be reached with the pointer.
- If another display covers the whole bottom edge of the chosen one, macOS cannot show the Dock there.
- With the Dock on the left or right side of the screen, DockPinned does nothing.
- If *Displays have separate Spaces* is off, the Dock stays on the main display anyway and DockPinned is not needed.
- Tested on Apple silicon with macOS 27 and three displays. It is built for macOS 14 and later, but reports from other versions and from Intel Macs are very welcome.

## Troubleshooting

**It does nothing.** Open its menu: the first line tells you what is going on. If the Accessibility switch is on but the menu still asks for permission, remove DockPinned from that list with the − button and add it again.

**The Dock still moved.** Please open an issue with your macOS version, how your displays are arranged, and the log:

```sh
/usr/bin/log show --last 1h --predicate 'subsystem == "io.github.karolr2001.DockPinned"'
```

The log contains display names and what the app did, nothing else. It never records where your pointer is or what you type.

## Contributing

Bug reports, translations and pull requests are welcome.

- **Translate:** copy `Resources/en.lproj` to `Resources/<language>.lproj` and change the right-hand side of each line.
- **Test:** `swift test` (needs Xcode).

| File | Role |
|---|---|
| `Sources/DockCore/Geometry.swift` | edges and displays, pure logic covered by tests |
| `Sources/DockPinned/EdgeGuard.swift` | the strips, and holding the pointer back |
| `Sources/DockPinned/DockMover.swift` | finding and moving the Dock |
| `Sources/DockPinned/Supervision.swift` | launch at login, recovery from crashes and freezes |
| `Sources/DockPinned/StatusMenu.swift` | the menu and the question about a new setup |
| `Sources/DockPinned/main.swift` | deciding when to guard, move and ask |

If DockPinned is useful to you, a ⭐ helps others find it.

## License

[MIT](LICENSE)
