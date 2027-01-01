# Ongli

**Mission Control for your tabs.** Search across Safari and Chrome windows on macOS, then jump to a tab with one shortcut.

[Download for Mac](https://github.com/aurelien-ideal/Ongli/releases/latest/download/Ongli-Mac.zip) · [Installation en français](Installation.txt) · [Report an issue](https://github.com/aurelien-ideal/Ongli/issues)

## Get started

Requires macOS 14 or later on Apple silicon or Intel. Unzip the release, move Ongli.app to Applications and open it. The current official GitHub release is signed by IDEAL CONNAISSANCES SAS and notarized by Apple. Local builds use ad hoc signing. Check the source before opening it and see [Apple’s security guidance](https://support.apple.com/102445).

Allow Automation for the browsers you want to use. Find Ongli in the menu bar under the stacked rectangles icon. The interface is in French.

| Shortcut | Action |
| --- | --- |
| ⌥ Tab | Open on the current desktop. Release to type a search. Press again to cycle through recently visited tabs across desktops. Release Option to switch or press Esc to cancel |
| ↑ ↓ and Return | Select and open a tab |
| ← → or Tab / ⇧ Tab | Change windows in the desktop overview |
| ⌥ ← → | Change desktops in the overview |
| ⌘ C | Copy the address |
| ⌘ W | Request tab closure with confirmation |
| ⌘ R | Refresh |
| Esc | Hide the palette |

## Living keyboard

The default adaptive guide starts with all shortcuts visible. After three successful uses of a gesture, its label recedes when inactive. The footer becomes compact and the active shortcut lights up. Recent history gets its own release prompt. In **Réglages → Clavier vivant**, choose adaptive, always visible, compact or off. You can also reset learning, adjust the glow or reduce motion.

| [Mint · Tabs](docs/keyboard-green.png) | [Cyan · Windows](docs/keyboard-cyan.png) | [Violet · History](docs/keyboard-violet.png) |
| --- | --- | --- |
| ![Tab selection](docs/keyboard-green.png) | ![Window navigation](docs/keyboard-cyan.png) | ![Release to open](docs/keyboard-violet.png) |

## Scope and privacy

Starting with 1.13, Sparkle checks the GitHub Pages appcast daily while running. GitHub receives the request, including your IP address. No tab data or search terms are included. Disable automatic checks in Settings or check manually from the menu bar. Choose Install Update to download and install a signed release. Earlier versions require one last manual installation.

Keyboard learning stores only three local counters, capped at three each. It does not save keystrokes or search terms.

Ongli reads the titles and URLs exposed by running browsers, including accessible private tabs. Inactive Safari tab groups and saved groups that are closed are outside its scope. The frontmost browser is sampled about every two seconds. Recent visits are held in memory until quit. Settings persist locally. Selected tab details pass to a local osascript process as arguments.

Ongli asks about site icons on first use and waits for your consent. Enabling them requests /favicon.ico directly from HTTPS sites, including potentially private ones. This can disclose your IP address and the timing of the request. No analytics or account is required.

Mission Control, the Sci-Fi theme and ⌥ Tab are the defaults. Within each desktop the most recently viewed tabs come first. Unseen tabs follow in browser order. Visit times reset when you quit.

The desktop overview uses private SkyLight APIs and may break with macOS updates. Desktop assignments can be approximate, especially with identical Chrome windows. A right-click lets you associate a window with a desktop for this session. This does not move the window.

## Build and test

Install Apple’s command line developer tools. Run these commands from the repository root. Node.js is only needed for the JavaScript tests.

```sh
./build.command
./Ongli.app/Contents/MacOS/Ongli --test
node test.js
./partager.command
```

The build fetches the pinned Sparkle framework and verifies its SHA-256 digest. The last command builds and checks a universal Ongli-Mac.zip. No signing credentials are required for local builds.

Created by Aurélien Boyer.

[MIT License](LICENSE) · [Website](https://aurelien-ideal.github.io/Ongli/)
