---
id: 2026-12-08-mac-speed-and-duplicates
date: 2026-12-08
kind: improved
platforms: [mac]
refs: [dry#2, dry#3]
---

**Dry.app now caches cropped grid thumbnails on disk, precomputes filter snapshots, and groups suspected duplicates into one-click merge clusters.** Scrolling, selection, and background status ticks stay responsive by removing per-tile SQLite lookups and moving JSON backup and publish sync planning off the main actor, while the duplicate finder combines full-frame and saddle features, tag consistency, GPS distance, and capture time.
