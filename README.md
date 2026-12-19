# FuzzyFinder

A native macOS `.dmg` Finder substitute powered by [`sharkdp/fd`](https://github.com/sharkdp/fd) and an `FSEvents`-backed sub-2ms in-memory fuzzy search engine.

FuzzyFinder gives you **both** a persistent 3-pane Finder-style browser window and a system-wide floating Quick Search panel (`⌥ Space`) with full macOS Finder actions (Quick Look, drag-and-drop, Move to Trash, Open With, Rename, Duplicate, Share Sheet, and optional `NSFileViewer` default-Finder registration).

---

## Key Features

- **100% `sharkdp/fd` parity:** Bundles `fd` inside `FuzzyFinder.app/Contents/Helpers/fd` (zero Homebrew or external runtime dependencies) with full support for:
  - Search modes: **Fuzzy** (default), **Regex** (`fd` default), **Glob** (`--glob`), **Fixed Strings** (`--fixed-strings`), and **Exact** (`--exact`)
  - Flags: Hidden (`-H`), No-Ignore (`-I`), Follow Links (`-L`), Full Path (`-p`), Case (`Smart` / `-s` / `-i`), File Types (`-t f/d/l/x/e`), Extensions (`-e`), Max Depth (`-d`), Size (`-S`), Modified (`--changed-within`), and Exclude (`-E`)
  - Respects `.gitignore`, `.fdignore`, `.ignore`, and global ignore rules identically to `fd`
  - Live equivalent `fd` CLI command bar with one-click copy
- **Sub-2ms interactive fuzzy search:** Seeds a per-root in-memory index using bundled `fd` (~90 ms for 100k files) and keeps it fresh via macOS `FSEvents` (`FSEventStreamCreate`). Handles macOS NFD/NFC Unicode filenames (e.g., `café` matches both `café` and `cafe`), CamelCase/word boundaries, and multi-token space-separated queries.
- **Native macOS Finder substitute:**
  - **Persistent 3-pane browser window:** Sidebar (Favorites, Volumes, Pinned Folders), clickable breadcrumb bar, collapsible `fd` filter strip, virtualized results list, and live Inspector & Preview pane (text snippets, Quick Look thumbnails, metadata, iCloud placeholder safety without triggering downloads).
  - **Global-hotkey Quick Search panel (`⌥ Space`):** Floating Spotlight-style `NSPanel` registered via Carbon HIToolbox (requires no Accessibility permission).
  - **Full Finder actions:** `Space` Quick Look (`QLPreviewPanel`), drag-and-drop (`public.file-url`) into any app, Open, Open With, Reveal in Finder, Open in Terminal, Copy Path, Copy File, Share Sheet (AirDrop/Mail/Messages), Rename, Duplicate, New Folder, and safe Move to Trash (`FileManager.trashItem`).
  - **Optional `NSFileViewer` integration:** Toggle in **Settings → Finder Substitute** to handle "Reveal in Finder" requests from other apps and revert back to Finder anytime.

---

## Architecture Benchmarks (102,000-File Tree, Apple Silicon)

| Engine / Operation | Measured Result |
|---|---|
| Bundled `fd` full enumeration (with `.gitignore`) | **90.4 ms** median (100,402 entries) |
| Bundled `fd` live filtered subprocess | **104.9 ms** median |
| Pure Swift `FileManager.enumerator` (no `.gitignore`) | **750.1 ms** (8.3× slower) |
| In-memory Swift UTF-8 fuzzy matcher (102k entries, `-O`) | **1.42 ms** median, **1.45 ms** p95 |

---

## Installation

1. Download `FuzzyFinder.dmg` from the [GitHub Releases](https://github.com/akshat2474/fuzzyfinder/releases) page.
2. Verify the download checksum against `SHA256SUMS.txt`:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
3. Open `FuzzyFinder.dmg` and drag **FuzzyFinder.app** into **Applications**.
4. **Ad-hoc signing note:** Releases built without an Apple Developer ID certificate are ad-hoc signed. On first launch, right-click `FuzzyFinder.app` → **Open**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/FuzzyFinder.app
   ```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌥ Space` | Toggle global Quick Search panel (customizable in Settings) |
| `⌘ F` | Focus search bar |
| `↑` / `↓` | Move selection |
| `↩` | Open file or browse into folder |
| `Space` / `⌘ Y` | Native macOS Quick Look |
| `⌘ [` / `⌘ ]` / `⌘ ↑` | Back / Forward / Enclosing folder |
| `⇧ ↩` | Rename selected item |
| `⌘ D` | Duplicate selected item |
| `⇧ ⌘ N` | New folder |
| `⌥ ⌘ C` | Copy full path |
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

## Attribution & License

- FuzzyFinder is licensed under the [MIT License](LICENSE).
- Bundles [`sharkdp/fd`](https://github.com/sharkdp/fd) (dual-licensed MIT / Apache-2.0). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [docs/FD_PARITY_SPEC.md](docs/FD_PARITY_SPEC.md).
