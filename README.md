<p align="center"><img src="docs/icon.png" width="160" alt="MacDeepClean app icon"></p>

# 🧹 MacDeepClean

> See what is filling your Mac, pick what goes, and get the space back. A native cleaner for macOS that shows every file before it touches it and sends everything to the Trash first.

[![Report Bug](https://img.shields.io/badge/Report-Bug-red)](https://github.com/VidiPT89/MacDeepClean/issues) [![Request Feature](https://img.shields.io/badge/Request-Feature-blue)](https://github.com/VidiPT89/MacDeepClean/issues) [![macOS](https://github.com/VidiPT89/MacDeepClean/actions/workflows/macos.yml/badge.svg)](https://github.com/VidiPT89/MacDeepClean/actions/workflows/macos.yml)

<p align="center">
  <img src="docs/screenshots/smart-scan.png" width="49%" alt="Smart Scan with the space found in each category">
  <img src="docs/screenshots/system-junk.png" width="49%" alt="System junk with every item listed before cleaning">
  <img src="docs/screenshots/duplicates.png" width="49%" alt="Duplicate files side by side">
  <img src="docs/screenshots/disk-map.png" width="49%" alt="Disk map showing what takes up space">
</p>

## ✨ Features

- ✅ Smart Scan: one button that checks every safe category at once, with the space found counting up live
- ✅ System junk: app caches, logs and crash reports, browser caches, Mail downloads, old installers and local iPhone and iPad backups, each with a plain note on what it is
- ✅ Developer junk: Xcode DerivedData, simulator caches and old device support, Homebrew, npm, Yarn, pnpm, pip, CocoaPods, Carthage, Swift Package Manager and Gradle caches, and forgotten `node_modules`
- ✅ Large and old files: filter by size, by when a file was last opened and by type, in a list or a grid with previews
- ✅ Duplicates: exact copies found by content, shown side by side, with one copy of each always kept
- ✅ Uninstaller: remove an app together with the support files, caches and preferences it leaves behind
- ✅ Leftovers: files that belong to apps no longer installed, for you to review
- ✅ Startup items: see every launch agent and daemon, and switch your own off and back on
- ✅ Disk map: an interactive ring chart of what takes up space, folder by folder, with a plain list as an alternative
- ✅ Trash: see how much it holds, on the Mac and on external drives, and empty it
- ✅ Everything goes to the Trash first, so a cleanup can be undone; only Empty Trash is permanent
- ✅ Put Back: the history remembers what each cleanup moved and returns it to where it was, without ever replacing a file
- ✅ You see the exact list and the total before anything is removed, and personal files are never selected for you
- ✅ Protected locations that the app never touches, plus your own exclusion list
- ✅ A personal file or duplicate edited after the scan is left where it is
- ✅ Photo and music libraries and password stores are protected wherever they are, and an app that is running keeps its files
- ✅ iCloud files that are not downloaded are never read, and a cleanup that touches iCloud Drive says so first
- ✅ Live disk, memory and CPU readings on the dashboard
- ✅ System Monitor: processor and memory charts, disk, battery and uptime as macOS reports them, with no memory "boosters"
- ✅ Menu bar companion: free space at a glance and a quick scan without opening the window
- ✅ History of every cleanup, with the space recovered over time, and export to CSV or JSON, without file names unless you include them
- ✅ Optional reminders, and a warning when the disk is nearly full
- ✅ Guided setup for Full Disk Access, and a demo mode with sample files, clearly labelled
- ✅ A short opening presentation, then straight into the app
- ✅ Language in Settings: Português (PT-PT) and English, independent of the system language
- ✅ Dark mode, Light mode and System mode, in Settings
- ✅ Motion throughout: a living scan button, rolling counters, items that sweep into the Trash and a disk map that grows as you explore
- ✅ VoiceOver labels, full keyboard navigation and Reduce Motion support
- ✅ Everything stays on the Mac: no accounts, no ads, no analytics and no network connections

## 🛠️ Tech Stack

| Category     | Technology                                        |
| ------------ | ------------------------------------------------- |
| Language     | Swift 6, with strict concurrency                  |
| UI           | SwiftUI, Canvas and Swift Charts                  |
| Architecture | Observation, with a UI-free scanning engine       |
| Engine       | Local Swift package, async and cancellable        |
| Hashing      | CryptoKit (SHA-256)                               |
| Storage      | JSON files in Application Support, on device      |
| Project      | XcodeGen                                          |
| Min. macOS   | 14.0 (Sonoma), Apple silicon and Intel            |

## 🚀 Quick Start

### Prerequisites

- macOS 14+ with Xcode 16+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) only if you change `project.yml` (`brew install xcodegen`)

### Installation

```bash
git clone https://github.com/VidiPT89/MacDeepClean.git
cd MacDeepClean
open MacDeepClean.xcodeproj
```

Set your own team in `DEVELOPMENT_TEAM` in `project.yml` (then `xcodegen generate`) or under Signing & Capabilities; a free personal team is enough. Select the `MacDeepClean` scheme and run with `⌘R`.

## 📖 Usage

On first launch, the setup guide explains what the app does and asks for **Full Disk Access** in System Settings, or lets you look around in **Demo mode** first. Without that access the app still works, with fewer locations covered.

Press **Scan** on the home screen to check every safe category. When it finishes, each category shows what it found; **Review details** opens the full list, where you can untick anything, preview a file or show it in Finder. **Clean** moves the selection to the Trash and shows the space recovered.

The sidebar opens each tool on its own: **System Junk**, **Developer**, **Large & Old Files**, **Duplicates**, **Uninstaller**, **Leftovers**, **Startup Items**, **Disk Map**, **Trash**, **History** and **System Monitor**. In **History**, open a cleanup to see what it moved and press **Put Back** to return an item to its place while it is still in the Trash. Drag an app onto the window to open it in the Uninstaller. The menu bar icon shows free space and starts a quick scan.

**Settings** is where you choose Português (PT-PT) or English, Dark, Light or System appearance, what Smart Scan includes, your exclusions, reminders, launch at login, and open the [privacy policy](PRIVACY.md): the app collects no data.

## 🧪 Testing

Run the engine checks:

```bash
./scripts/test.sh
```

They run on temporary folders, never on your home folder, and cover the deletion guard and every protected location, each scanner, size accounting, duplicate grouping, the uninstaller and leftovers matching, startup items, exclusions, cancelling a scan, the history, putting items back, the export, and that every user-facing string exists in both languages.

Run the Xcode unit and UI tests:

```bash
xcodebuild test -project MacDeepClean.xcodeproj -scheme MacDeepClean \
  -destination 'platform=macOS'
```

The UI tests start the app with `-uiTesting`, which uses sample files in a temporary folder, a clean store in English, and skips the opening presentation. They drive the real pointer, so leave the Mac alone while they run.

Build the app:

```bash
xcodebuild -project MacDeepClean.xcodeproj -scheme MacDeepClean \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

`./scripts/build-app.sh` builds the Release app into `build/MacDeepClean.app`, signed to run on your own Mac. Sharing it with other Macs needs a Developer ID signature and notarization, which this repository does not set up.

The `MacDeepCleanAppStore` scheme builds the same app inside the App Sandbox. That build reads only the folders you choose in the standard macOS panel, remembers the choice, and shows startup items without changing them. Signing it needs your own team: pass `DEVELOPMENT_TEAM=<your team id>` to `xcodebuild`.

The screenshots above come from the app itself, in demo mode: `./scripts/screenshots.sh` builds it and takes them again.

## 📄 License

Distributed under the MIT License. See [LICENSE](LICENSE) for details.

## 👨‍💻 Author

**David Arsénio Martins**

🌐 Website: [ividi.dev](https://ividi.dev/)
🐙 GitHub: [@VidiPT89](https://github.com/VidiPT89/)

## 🤝 Contributing

Issues and feature requests are welcome on the [issues page](https://github.com/VidiPT89/MacDeepClean/issues).

---

<p align="center">Developed by <a href="https://ividi.dev/">David Arsénio Martins</a></p>
<p align="center">If you like this project, consider giving it a ⭐</p>
