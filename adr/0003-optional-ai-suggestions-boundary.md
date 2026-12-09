# 0003. Optional AI suggestions boundary

- **Status:** Superseded by [0006-on-device-vision-model.md](0006-on-device-vision-model.md)
- **Date:** 2026-12-07

## Context

Tagging hundreds of sightings (`bikeBrand`, `bagOrigin`, `bagType`, `bagColor`, `integrity`) and tightening Framing boxes by hand is repetitive. However, running vision API calls automatically on every photo risks unrequested API spend, sending private GPS and camera headers to third-party servers, and overwriting human curation decisions.

## Decision

AI assistance in `macos/` is optional, triggered on demand by the user (`A` shortcut in Triage), and bounded by four rules:

1. **Metadata stripped on egress**: Resize the oriented Hero Capture to a preview JPEG (sRGB, max `1024px` long edge) and strip all EXIF and GPS dictionaries before sending bytes to any provider.
2. **Isolated staging storage**: Store unconfirmed proposals in `Specimen.pendingSuggestionJSON`, separate from confirmed Specimen fields.
3. **Human confirmation required**: Render proposed Framing as a dashed ghost box and proposed tags as suggestion chips. Never overwrite fields that already hold user values. Commit changes only when the user confirms (`⌘⇧A` or chip click).
4. **Local secret storage**: Store any provider API key in the macOS Keychain, never in SwiftData, source files, or backups.

## Consequences

- Triage works completely offline and at zero API cost by default.
- Human taxonomy authority remains explicit and auditable.
- Optional batch pre-processing in Phase 4 can reuse the same `SuggestionProvider` protocol and `pendingSuggestionJSON` staging slot without changing core data rules.
