---
id: 2026-12-13-print-waitlist-and-book-editor
date: 2026-12-13
kind: new
platforms: [web]
refs: []
---

**Print edition waitlist on About and an unlisted `/book` spread editor.** Visitors can leave an email at `/about#print` (stored privately in Cloudflare R2 via `/api/waitlist`, linked from the footer as Print edition). An unlisted `/book` layout editor builds a 100-page dummy from live archive plates with `1x1`, `2x2`, `3x3`, and `4x4` spreads, saves edits locally and as JSON, and exports an InDesign sequence CSV.
