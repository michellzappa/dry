# 0001. PhotoKit reference over library copy

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Field capture uses iPhone cameras synced through iCloud Photo Library. Copying original HEIC files into a separate macOS application container doubles local disk use and drifts when edits or metadata updates happen in Apple Photos. At the same time, SwiftData alone is fragile if a user rebuilds their Apple Photos database or moves to a new Mac, because `PHAsset.localIdentifier` values are scoped to one local Photos library.

## Decision

Dry reads directly from a configured Apple Photos Album through PhotoKit without copying original HEIC files, and never modifies or deletes assets in Apple Photos.

To protect curation metadata against library changes:

- Store both `PHAsset.localIdentifier` and `PHCloudIdentifier` (when available) on every `Capture`.
- Flag assets removed from the Album with `missingFromPhotos = true` instead of deleting local `Capture` or `Specimen` records.
- Mirror all `Specimen` and `Capture` metadata into an automatic `dry-library-backup.json` file alongside the SwiftData store.

## Consequences

- Zero duplicate HEIC storage on disk.
- New photos synced via iCloud appear automatically through `PHPhotoLibraryChangeObserver`.
- Export rendering depends on Photos and iCloud Photo Library availability for full-resolution `PHImageManager` requests.
- Cross-Mac recovery relies on `dry-library-backup.json` and `PHCloudIdentifier` relinking.
