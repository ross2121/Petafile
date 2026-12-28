# Petalfile

Your files, sorted by what is inside them. A native macOS app that reads your documents, photos and notes on your Mac, gives them clear names and files them into folders. Nothing leaves your Mac.

[![Petalfile demo](docs/screenshot.png)](docs/petalfile-demo.mp4)

▶ [Watch the 1-minute demo](docs/petalfile-demo.mp4)

## What it does

| | |
|---|---|
| **Sort by content** | Reads text inside PDFs, notes, spreadsheets and screenshots and files each one into Finance, Travel, Tax, Contracts, Documents and more. |
| **Rename by content** | `Document (3).pdf` becomes `Western Power Distribution Electricity Bill $62.40 2026-11-20.pdf`. Clear names are left alone. |
| **Moves real files** | Everything happens in Finder, not inside an app library. |
| **Auto-sort** | Watches a folder such as Downloads from the menu bar and files new arrivals as they land. |
| **Search by meaning** | "flight to Tokyo" finds the boarding pass and the hotel booking. |
| **Command bar (⌘K)** | Type what you want ("move last month's receipts to Taxes") and preview the moves before anything happens. |
| **Collections** | Spots trips, studies and photo memories, and bundles receipts into a zip for taxes or expense claims. |
| **Rules in plain English** | "Bank statements go in Finance, by year." It also learns when you move a sorted file somewhere else. |
| **Clean Up** | Finds old installers, duplicates and near-duplicates and moves them to an "Old files" folder. It never deletes. |
| **Undo anything** | Every move and rename is in History with an Undo button. |
| **Works everywhere** | Finder right-click (Sort with Petalfile, Rename with Petalfile), Shortcuts actions (Sort Folder, Sort Downloads, Find Files) and a notch notification. |
| **Languages** | English, German, Spanish, Hindi and Japanese. |

Apple Intelligence improves titles when it is available. Without it, Petalfile uses its own on-device extraction for senders, amounts and dates.

## Requirements

- macOS 26 or later
- Xcode 26 to build

## Build and run

```bash
zsh scripts/build_release.sh
open build/Petalfile.app
```

Signed and notarised build:

```bash
SIGN_IDENTITY="Developer ID Application: …" TEAM_ID=XXXXXXXXXX zsh scripts/build_release.sh
```

The Xcode project is generated from `scripts/gen_xcodeproj.py`.

## Tests

```bash
swift test
```

54 tests cover naming, extraction, rules, moves and undo, search, collections, receipts, clean up and camera import.

## Demo

```bash
zsh scripts/build_release.sh
bash scripts/demo_video.sh
```

`scripts/demo_folder.sh` creates a messy sample folder in `/tmp/petal-tour`. The app runs a scripted tour with `--tour --record`, saves its own window frames without any screen-recording permission, and `ffmpeg` turns them into `docs/petalfile-demo.mp4`.

## Not done yet

- Widgets, Finder Sync badges and notarisation need a Developer ID signing identity.
- Licence keys need a payment provider.
- Hindi and Japanese strings need a native speaker's review.
