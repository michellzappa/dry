# Dry Analytics Data Sheet

Status: active (2026-12-08). Follows `factory/standards/telemetry.md`.

## Site analytics (`dry.michellzappa.com`)

- Provider: cookieless Plausible proxied through first-party Worker routes (`GET /api/script.js` and `POST /api/event`). No direct script or beacon request goes to `plausible.io` from the visitor's browser.
- What is sent: page name (`https://dry.michellzappa.com` + pathname), allowed `utm_*` / `ref` parameters, referrer origin, user-agent header, and forwarding IP (`cf-connecting-ip`) for session counting without cookies or persistent storage.
- What is never sent: cookies, local storage identifiers, account IDs, full GPS coordinates, or visitor queries other than `utm_*` and `ref`.
- Privacy signals: `DNT: 1` and `Sec-GPC: 1` requests return `202` and forward nothing upstream.
- Retention: Plausible aggregate analytics retention applies on the `dry.michellzappa.com` property.

## macOS app (`Dry.app`)

- `Dry.app` collects zero usage analytics, crash telemetry, or third-party tracking SDKs.
- All Photos library scans, Vision feature prints, OCR, and nearest-neighbor predictions run locally on-device.
