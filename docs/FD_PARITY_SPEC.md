# `sharkdp/fd` Parity Specification

Audited upstream repository: `https://github.com/sharkdp/fd`
Pinned commit: `d5e53849ce96ee1dd8a9a8daa50942bc820d7811`
Bundled binary target: `fd` (`v10.5.2`, arm64/universal, system dylibs only)

## Search Modes
| Mode | `fd` Flag | Parity Mechanism |
|---|---|---|
| Fuzzy (interactive default) | Seeded by `fd`, ranked in-memory | `fd` handles traversal, `.gitignore`/`.fdignore`/`.ignore`, excludes, hidden, depth, symlinks; Swift UTF-8 scorer ranks subsequences in ~1.5 ms |
| Regex (`fd` default) | *(default)* | Executed directly by bundled `fd` |
| Glob | `--glob` (`-g`) | Executed directly by bundled `fd` |
| Fixed strings | `--fixed-strings` (`-F`) | Executed directly by bundled `fd` |
| Exact | `--exact` | Executed directly by bundled `fd` (with fallback check if older `fd`) |

## Flags & Semantics
- **Smart-case (default):** case-insensitive unless pattern has an uppercase character; explicit `-s`/`--case-sensitive` and `-i`/`--ignore-case` overrides.
- **Hidden files:** skipped by default; `-H`/`--hidden` includes dotfiles and dot-directories.
- **Ignore files:** respects `.gitignore`, `.ignore`, `.fdignore`, and global gitignore by default; `-I`/`--no-ignore` disables all ignore rules; `--no-ignore-vcs` disables VCS ignores only.
- **Symlinks:** not followed by default; `-L`/`--follow` follows symlinks safely.
- **Full path matching:** matches filename only by default; `-p`/`--full-path` matches against the full relative/absolute path.
- **Depth bounds:** `-d`/`--max-depth <N>` and `--min-depth <N>`.
- **File types (`-t`/`--type`):** union of `f` (file), `d` (directory), `l` (symlink), `x` (executable), `e` (empty).
- **Extensions (`-e`/`--extension`):** multiple comma/space-separated extensions, normalized without leading dot.
- **Exclude globs (`-E`/`--exclude`):** repeatable glob exclusions.
- **Size filter (`-S`/`--size`):** `fd` size syntax (e.g. `+10m`, `-500k`).
- **Modified time (`--changed-within`, `--changed-before`):** `fd` duration/date syntax (e.g. `1d`, `2weeks`, `2026-01-01`).
- **Filesystem boundary:** `--one-file-system` and `--prune`.
- **Null-delimited safe I/O:** `-0 --color never` so filenames containing spaces, quotes, Unicode NFD/NFC, or newlines are parsed losslessly.

## Intentional GUI Enhancements Beyond CLI `fd`
- Real-time `FSEvents` index refresh for instant fuzzy typing across 100k+ entries without re-walking disk on each keystroke.
- macOS Finder actions: Quick Look (`QLPreviewPanel`), drag-and-drop (`public.file-url`), Move to Trash (`FileManager.trashItem`), Open / Open With, Rename, Duplicate, New Folder, Share Sheet, Copy Path / Copy File, Reveal in Finder, Open in Terminal, and optional `NSFileViewer` registration.
- NFD→NFC Unicode normalization in fuzzy matching so macOS decomposed filenames (e.g. `cafe\u0301`) match composed queries (`café` or `cafe`).
