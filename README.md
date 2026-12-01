# Kompter

A native macOS system monitor written in Swift (SwiftUI + AppKit), covering what Pulse does:

- Overview, CPU (per core E/P, heatmap, load average), Memory (by type, by app, pressure, swap), Disk (volumes, read/write), Network (interfaces, per process traffic, connections and listening ports, latency), Graphics, Power (chip power by component via IOReport, battery, keeping awake, temperatures)
- Processes: list, tree and by app, search, sort, inspector, quit and force quit (with administrator fallback)
- Apps: installed apps with size, source, architecture, last opened, uninstall; Homebrew formulae and casks (update, uninstall, remove old versions); mise tools
- Cleanup: caches, developer builds, package caches, logs, temporary files, installers, old agent sessions, Trash
- Storage Map: a Voronoi treemap of the whole disk, drill down into any folder
- Menu bar measures with a popover, settings for interval, colors, appearance and login item

## Build

```bash
./scripts/bundle.sh
open build/Kompter.app
```

Requires macOS 14 or later and the Swift 5.10+ toolchain (Xcode or Command Line Tools).
