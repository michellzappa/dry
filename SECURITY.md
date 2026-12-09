# Security Policy

## Reporting a vulnerability

Report security issues privately through GitHub Security Advisories at
https://github.com/michellzappa/dry/security/advisories/new. Do not open a public
issue for an unpatched vulnerability or exposed credential.

## Architecture boundaries

- **Read-only PhotoKit access:** `Dry.app` reads the selected Apple Photos album
  by reference and never modifies or deletes assets in Photos.
- **Public privacy:** Images uploaded to R2 (`dry-media`) have EXIF and GPS
  metadata stripped before upload. Coordinates published in `specimens.json`
  are snapped onto a 150-metre grid. The policy is fixed in `Dry.app`, and the
  Worker refuses a manifest with `gpsPolicy: "exact"`.
- **Publish authentication:** Write routes under `/api/publish/*` require a
  bearer token verified in `web/worker/index.js` using constant-time SHA-256
  comparison against `DRY_PUBLISH_TOKEN`. The Worker fails closed (`503`) if the
  secret is unset.
- **No secrets in git:** API keys and publish tokens live only in macOS Keychain
  and Cloudflare Worker secrets.
