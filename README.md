<p align="center">
  <img src="docs/screenshots/app-icon.png" width="118" alt="FuzzyFinder App Icon" />
</p>

<h1 align="center">FuzzyFinder</h1>

<p align="center">
  A native macOS <code>.dmg</code> Finder substitute powered by <a href="https://github.com/sharkdp/fd"><code>sharkdp/fd</code></a> and an <code>FSEvents</code>-backed sub-2ms fuzzy search engine.
</p>

<p align="center">
  <a href="https://fuzzyfinder.vercel.app"><strong>Website</strong></a> ·
  <a href="https://github.com/akshat2474/fuzzyfinder/releases/latest/download/FuzzyFinder.dmg"><strong>Download Latest DMG</strong></a> ·
  <a href="https://github.com/akshat2474/fuzzyfinder/releases"><strong>Releases</strong></a> ·
  <a href="https://github.com/GithubAnant/fuzzyfinder-website"><strong>Website Source</strong></a>
</p>

---

## Demo

![FuzzyFinder Demo](docs/demo/fuzzyfinder-demo.webp)

> **Full 1080p 30fps MP4:** [Watch / Download `fuzzyfinder-demo.mp4`](docs/demo/fuzzyfinder-demo.mp4) (also live at [fuzzyfinder.vercel.app](https://fuzzyfinder.vercel.app) and attached to [Releases](https://github.com/akshat2474/fuzzyfinder/releases)).

---

## Screenshots

### Finder Icon View (Native macOS Folders, Sidebar, Path Bar & Status Bar)
![FuzzyFinder Icon View](docs/screenshots/finder-icons.png)

### Live `fd` + Fuzzy Search in List View with Preview Inspector
![FuzzyFinder List View & Fuzzy Search](docs/screenshots/finder-list-search.png)

### Miller Column View
![FuzzyFinder Column View](docs/screenshots/finder-columns.png)

### System-Wide Floating Quick Search Panel (`⌃ Space`)
![FuzzyFinder Quick Search Panel](docs/screenshots/quick-panel.png)

---

## Key Features

- **Authentic macOS Finder Experience:**
  - **Three Finder Views:** **Icons** (`⌘1`), **List** (`⌘2`, sortable `Name` / `Date Modified` / `Size` / `Kind`), and **Columns** (`⌘3`, Miller columns with live preview).
  - **Direct Folder Browsing + Instant Recursive Search:** Browses exact direct folder contents with real macOS folder/file icons, bottom Path Bar, and live disk free space (`"11 items, 237.89 GB available"`). Typing in the toolbar search box switches seamlessly into sub-2ms recursive fuzzy/`fd` search across the entire subtree.
  - **Butter-Smooth Window Resizing:** Uses an O(1) `NSCache`-backed `IconCache`, pre-formatted batch-prefetched metadata, plain-text fast paths, and native macOS `.inspector` / `NavigationSplitView` — eliminating synchronous `NSWorkspace` IPC during live drag resizing.
  - **Real Finder Sidebar & Instant Switching:** Favorites (`Applications`, `Desktop`, `Documents`, `Downloads`, Home, `Pictures`, `Music`, `Movies`, `Trash`), `iCloud Drive`, Pinned Folders, `Macintosh HD` & mounted Volumes — with off-main-thread cooperative listing, bounded revisit caching (`0.056 ms` cached revisits), and debounced recursive prewarming. Includes `Space` Quick Look (`QLPreviewPanel`), drag-and-drop (`public.file-url`), Open / Open With, Reveal in Finder, Open in Terminal, Copy Path / Copy File, Share Sheet (AirDrop/Mail/Messages), Rename, Duplicate, New Folder, safe Move to Trash (`FileManager.trashItem`), and crash-free `CFPreferences`-backed `NSFileViewer` registration.
- **100% `sharkdp/fd` Parity:**
  - Bundles `fd` (`v10.5.2`) inside `FuzzyFinder.app/Contents/Helpers/fd` with zero Homebrew or external runtime dependencies.
  - Supports **Fuzzy** (default), **Regex**, **Glob** (`--glob`), **Fixed Strings** (`--fixed-strings`), and **Exact** (`--exact`) modes; smart-case / `-s` / `-i`; `-H` hidden; `-I` no-ignore; `-L` follow links; `-p` full path; `-t` (`f`/`d`/`l`/`x`/`e`); `-e` extensions; `-d` max depth; `-S` size; `--changed-within`; `-E` excludes; and a live equivalent `fd` CLI command bar with one-click copy.
  - Respects `.gitignore`, `.fdignore`, `.ignore`, and global ignore rules identically to `fd`, and keeps the in-memory index fresh via macOS `FSEvents`.
- **Raycast-Style Background Mode & Quick Search Panel (`⌃ Space`):**
  - Runs silently in the background by default (`LSUIElement`, with **Show in Dock** and **Show in Menu Bar** both off by default — toggle either anytime in Settings or from the Quick Panel's gear menu / `⌘,`).
  - Floating Spotlight-style `NSPanel` registered via Carbon `RegisterEventHotKey` (requires no Accessibility permission) — opens **only** the compact search rectangle without raising the main Finder window, sharing the warmed `fd` index.
  - Includes a built-in 3-step first-launch **Welcome Guide**, **Sparkle 2** EdDSA-signed auto-updates, optional Menu Bar icon, **Open Automatically at Login** (`SMAppService` + LaunchAgent fallback), and `NSFileViewer` toggle.

---

## Architecture Benchmarks (102,000-File Tree, Apple Silicon)

| Engine / Operation | Measured Result |
|---|---|
| Bundled `fd` full enumeration (with `.gitignore`) | **90.4 ms** median (100,402 entries) |
| Bundled `fd` live filtered subprocess | **104.9 ms** median |
| Pure Swift `FileManager.enumerator` (no `.gitignore`) | **750.1 ms** (8.3× slower) |
| In-memory Swift UTF-8 fuzzy matcher (102k entries, `-O`) | **1.42 ms** median, **1.45 ms** p95 |
| Cached sidebar folder revisit (1,200-file folders, PR #4) | **0.056 ms** median (down from **90.07 ms**) |

---

## Installation & Auto-Updates

1. Download the latest `FuzzyFinder.dmg` from **[fuzzyfinder.vercel.app](https://fuzzyfinder.vercel.app)** or direct from **[GitHub Releases](https://github.com/akshat2474/fuzzyfinder/releases/latest/download/FuzzyFinder.dmg)**.
2. *(Optional)* Verify the download checksum against `SHA256SUMS.txt`:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
3. Open `FuzzyFinder.dmg` and drag **FuzzyFinder.app** into **Applications**.
4. **Ad-hoc signing note:** Releases built without an Apple Developer ID certificate are ad-hoc signed. On first launch, right-click `FuzzyFinder.app` → **Open**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/FuzzyFinder.app
   ```
5. **First launch & background mode:** FuzzyFinder opens a quick 3-step **Welcome Guide** on first launch, then runs silently in the background like Raycast (Dock & Menu Bar icons off by default). Press **`⌃ Space`** anywhere to search, or click the Quick Panel **gear icon (`⌘,`)** anytime to open Settings, toggle Dock/Menu Bar visibility, or check for updates.
6. **Automatic updates (Sparkle 2):** FuzzyFinder checks [appcast.xml](appcast.xml) automatically every 24 hours and verifies every update with an EdDSA (`ed25519`) signature — no manual re-downloads needed after `v0.2.7+`.

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌃ Space` | Toggle standalone Quick Search panel (customizable in Settings) |
| `⌘ ,` | Open Settings (works from Quick Panel or Finder window) |
| `⌫` | Go to parent folder in Quick Panel (when search query is empty) |
| `⌘ 1` / `⌘ 2` / `⌘ 3` | Switch view: Icons / List / Columns |
| `⇧ ⌘ .` | Show / hide hidden files (`--hidden`) |
| `⌥ ⌘ P` | Show / hide Preview Inspector |
| `⌘ F` | Focus search bar |
| `↑` / `↓` | Move selection |
| `↩` | Open file or browse into folder |
| `Space` / `⌘ Y` | Native macOS Quick Look |
| `⌘ [` / `⌘ ]` / `⌘ ↑` | Back / Forward / Enclosing folder |
| `⇧ ↩` | Rename selected item |
| `⌘ D` | Duplicate selected item |
| `⇧ ⌘ N` | New folder |
| `⌥ ⌘ C` | Copy pathname |
| `⌘ ⌫` | Move to Trash |
| `⌘ R` | Refresh `fd` index |

---

## Building & Testing from Source

Requirements: macOS 14+ (Sonoma or newer), Xcode / Swift 6+, and `fd` (`brew install fd`) available at build time (the built `.app` bundles `fd` internally and has zero Homebrew runtime dependencies).

```bash
# Run Debug & Release test suites (differential fd parity, fuzzy scoring, FSEvents, file ops)
make test
make test-release

# Build self-contained FuzzyFinder.app + FuzzyFinder.dmg and run clean-room verification
make verify
```

To sign with an Apple Developer ID certificate:
```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build_dmg.sh
```

---

## Contributors

Thanks to everyone who has helped build and polish FuzzyFinder:

<table>
  <tr>
    <td align="center" width="190">
      <a href="https://github.com/akshat2474">
        <img src="https://avatars.githubusercontent.com/u/172255823?v=4&s=96" width="64" height="64" alt="Akshat Singh" /><br />
        <sub><b>Akshat Singh</b></sub>
      </a><br />
      <sub>Creator & Maintainer</sub>
    </td>
    <td align="center" width="190">
      <a href="https://github.com/GithubAnant">
        <img src="https://avatars.githubusercontent.com/u/89266869?v=4&s=96" width="64" height="64" alt="Anant Singhal" /><br />
        <sub><b>Anant Singhal</b></sub>
      </a><br />
      <sub><a href="https://fuzzyfinder.vercel.app">Website</a> · <a href="https://github.com/akshat2474/fuzzyfinder/pull/1">#1</a> · <a href="https://github.com/akshat2474/fuzzyfinder/pull/3">#3</a> · <a href="https://github.com/akshat2474/fuzzyfinder/pull/4">#4</a></sub>
    </td>
  </tr>
</table>

- **Website:** Designed and built by [@GithubAnant](https://github.com/GithubAnant) — live at **[fuzzyfinder.vercel.app](https://fuzzyfinder.vercel.app)** ([source repo](https://github.com/GithubAnant/fuzzyfinder-website)).

---

## Attribution & License

- FuzzyFinder is licensed under the [MIT License](LICENSE).
- Bundles [`sharkdp/fd`](https://github.com/sharkdp/fd) (dual-licensed MIT / Apache-2.0) and [`Sparkle`](https://github.com/sparkle-project/Sparkle) (MIT License) for EdDSA-verified auto-updates. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [docs/FD_PARITY_SPEC.md](docs/FD_PARITY_SPEC.md).
