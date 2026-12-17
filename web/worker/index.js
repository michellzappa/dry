import printExclude from "../lib/print-exclude.json" with { type: "json" };
import printPrices from "../lib/print-prices.json" with { type: "json" };
import printSizes from "../lib/print-sizes.json" with { type: "json" };
import siteCopy from "../lib/site-copy.json" with { type: "json" };
import { contactHref } from "../lib/contact.ts";
import { buildFacetPath, facetValuesFromQuery, parseFacetPath } from "../lib/facet-path.ts";
import {
  getSiteCopy,
  getUiCopy,
  localizePath,
  stripLocalePrefix,
  translateTaxonomyLabel,
} from "../lib/i18n.ts";
import { SHORT_CODE_RE, shortPrintCode } from "../lib/short-code.ts";
import { formatWeatherLabel } from "../lib/weather.ts";

const PLAUSIBLE_DOMAIN = siteCopy.plausibleDomain;
const PLAUSIBLE_SCRIPT_URL = "https://plausible.io/js/script.js";
const PLAUSIBLE_EVENT_URL = "https://plausible.io/api/event";

const SECURITY_HEADERS = [
  ["X-Content-Type-Options", "nosniff"],
  ["Referrer-Policy", "strict-origin-when-cross-origin"],
  ["X-Frame-Options", "DENY"],
];

const MAX_MANIFEST_BYTES = 5 * 1024 * 1024;
const MAX_MASTER_IMAGE_BYTES = 25 * 1024 * 1024;
const MAX_VARIANT_IMAGE_BYTES = 5 * 1024 * 1024;

const GPS_POLICIES = new Set(["coarsen10m", "coarsen150m", "buurtCentroid", "exact", "omit"]);
const CAMERA_PROFILES = new Set(["iphone15Pro5x", "iphoneAir2x", "other"]);
const ASPECT_RATIOS = new Set(["4:5", "1:1", "3:4"]);

const FALLBACK_TAXONOMY = {
  version: 1,
  bagOrigin: [],
  bagType: [],
  bagColor: [],
  bikeBrand: [],
  integrity: [],
  bikeState: [
    { id: "parked", label: "Parked" },
    { id: "mounted", label: "Mounted" },
  ],
  saddleFacing: [
    { id: "left", label: "Left" },
    { id: "right", label: "Right" },
  ],
  cameraProfile: [],
  aspectRatios: [],
};

function withSecurityHeaders(response, { includeVaryAccept = false, cacheControl = null, robotsTag = null } = {}) {
  const noBody = response.status === 204 || response.status === 304;
  const res = new Response(noBody ? null : response.body, {
    status: response.status,
    statusText: response.statusText,
    headers: response.headers,
  });

  for (const [key, value] of SECURITY_HEADERS) {
    res.headers.set(key, value);
  }
  if (includeVaryAccept) {
    const existingVary = res.headers.get("Vary") || "";
    const parts = existingVary
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean);
    if (!parts.some((p) => p.toLowerCase() === "accept")) {
      res.headers.append("Vary", "Accept");
    }
  }
  if (cacheControl) {
    res.headers.set("Cache-Control", cacheControl);
  }
  if (robotsTag) {
    res.headers.set("X-Robots-Tag", robotsTag);
  }

  const contentType = res.headers.get("Content-Type") || "";
  if (/^text\/(html|plain)$/i.test(contentType)) {
    res.headers.set("Content-Type", `${contentType}; charset=utf-8`);
  }
  return res;
}

function jsonResponse(payload, status = 200, extraHeaders = {}) {
  const headers = new Headers({
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    ...extraHeaders,
  });
  return withSecurityHeaders(
    new Response(JSON.stringify(payload), { status, headers })
  );
}

function textResponse(body, contentType, status = 200, options = {}) {
  const headers = new Headers({
    "Content-Type": contentType,
  });
  if (options.etag) {
    headers.set("ETag", options.etag);
  }
  return withSecurityHeaders(new Response(body, { status, headers }), options);
}

function wantsMarkdown(request) {
  const accept = request.headers.get("Accept") || "";
  return accept.toLowerCase().includes("text/markdown");
}

function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function emptyBundleManifest() {
  return {
    schemaVersion: 1,
    exportedAt: "1970-01-01T00:00:00.000Z",
    taxonomyVersion: 1,
    gpsPolicy: "coarsen10m",
    specimens: [],
  };
}

function normalizeEtag(etag) {
  return String(etag || "")
    .trim()
    .replace(/^W\//i, "")
    .replace(/^"+|"+$/g, "");
}

function matchesIfNoneMatch(headerValue, etag) {
  if (!headerValue || !etag) return false;
  if (headerValue.trim() === "*") return true;
  const target = normalizeEtag(etag);
  return headerValue
    .split(",")
    .map((part) => normalizeEtag(part))
    .some((candidate) => candidate === target);
}

function isPlainObject(value) {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

function isNullableString(value) {
  return value === null || typeof value === "string";
}

function isNullableFiniteNumber(value) {
  return value === null || (typeof value === "number" && Number.isFinite(value));
}

function isIsoDateTimeString(value) {
  return typeof value === "string" && !Number.isNaN(Date.parse(value));
}

function hasExactAllowedKeys(obj, requiredKeys, optionalKeys = []) {
  const allowed = new Set([...requiredKeys, ...optionalKeys]);
  for (const key of requiredKeys) {
    if (!Object.prototype.hasOwnProperty.call(obj, key)) {
      return `missing key "${key}"`;
    }
  }
  for (const key of Object.keys(obj)) {
    if (!allowed.has(key)) {
      return `unexpected key "${key}"`;
    }
  }
  return null;
}

const LABEL_SOURCES = new Set(["human", "model"]);
const UUID_REGEX = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

function isNullableUnitNumber(value) {
  return value === null || (typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 1);
}

function validateMlSummary(summary) {
  if (summary === null) return null;
  if (!isPlainObject(summary)) return "mlSummary must be an object or null.";
  const summaryErr = hasExactAllowedKeys(summary, [
    "modelName",
    "scannedCount",
    "handLabeledBagOriginCount",
    "modelClassifiedBagOriginCount",
    "modelClassifiedBagColorCount",
    "modelClassifiedBikeBrandCount",
    "distinctBagBrandsTrained",
    "leaveOneOutEvaluatedCount",
    "leaveOneOutCorrectCount",
    "leaveOneOutAccuracy",
    "exemplarSpecimenId",
    "exemplarNeighbors",
  ]);
  if (summaryErr) return `mlSummary ${summaryErr}.`;
  if (typeof summary.modelName !== "string" || summary.modelName.length === 0) {
    return "mlSummary.modelName must be non-empty string.";
  }
  for (const key of [
    "scannedCount",
    "handLabeledBagOriginCount",
    "modelClassifiedBagOriginCount",
    "modelClassifiedBagColorCount",
    "modelClassifiedBikeBrandCount",
    "distinctBagBrandsTrained",
    "leaveOneOutEvaluatedCount",
    "leaveOneOutCorrectCount",
  ]) {
    if (!Number.isInteger(summary[key]) || summary[key] < 0) {
      return `mlSummary.${key} must be integer >= 0.`;
    }
  }
  if (!isNullableUnitNumber(summary.leaveOneOutAccuracy)) {
    return "mlSummary.leaveOneOutAccuracy is invalid.";
  }
  if (
    summary.exemplarSpecimenId !== null &&
    (typeof summary.exemplarSpecimenId !== "string" || !UUID_REGEX.test(summary.exemplarSpecimenId))
  ) {
    return "mlSummary.exemplarSpecimenId is invalid.";
  }
  if (!Array.isArray(summary.exemplarNeighbors)) {
    return "mlSummary.exemplarNeighbors must be an array.";
  }
  for (let i = 0; i < summary.exemplarNeighbors.length; i += 1) {
    const n = summary.exemplarNeighbors[i];
    if (!isPlainObject(n)) return `mlSummary.exemplarNeighbors[${i}] must be an object.`;
    const nErr = hasExactAllowedKeys(n, ["specimenId", "similarity", "bagOrigin"]);
    if (nErr) return `mlSummary.exemplarNeighbors[${i}] ${nErr}.`;
    if (typeof n.specimenId !== "string" || !UUID_REGEX.test(n.specimenId)) {
      return `mlSummary.exemplarNeighbors[${i}].specimenId is invalid.`;
    }
    if (typeof n.similarity !== "number" || !Number.isFinite(n.similarity) || n.similarity < 0 || n.similarity > 1) {
      return `mlSummary.exemplarNeighbors[${i}].similarity is invalid.`;
    }
    if (typeof n.bagOrigin !== "string" || n.bagOrigin.length === 0) {
      return `mlSummary.exemplarNeighbors[${i}].bagOrigin is invalid.`;
    }
  }
  return null;
}

function validateManifest(data) {
  if (!isPlainObject(data)) {
    return "Bundle root must be an object.";
  }
  const rootKeyErr = hasExactAllowedKeys(
    data,
    [
      "schemaVersion",
      "exportedAt",
      "taxonomyVersion",
      "gpsPolicy",
      "specimens",
    ],
    ["mlSummary"]
  );
  if (rootKeyErr) return `Root ${rootKeyErr}.`;

  if (data.schemaVersion !== 1) {
    return "schemaVersion must be 1.";
  }
  if (!isIsoDateTimeString(data.exportedAt)) {
    return "exportedAt must be an ISO-8601 date-time string.";
  }
  if (!Number.isInteger(data.taxonomyVersion) || data.taxonomyVersion < 1) {
    return "taxonomyVersion must be an integer >= 1.";
  }
  if (!GPS_POLICIES.has(data.gpsPolicy)) {
    return "gpsPolicy is invalid.";
  }
  if (Object.prototype.hasOwnProperty.call(data, "mlSummary")) {
    const mlSummaryErr = validateMlSummary(data.mlSummary);
    if (mlSummaryErr) return mlSummaryErr;
  }
  if (!Array.isArray(data.specimens)) {
    return "specimens must be an array.";
  }

  const seenSlugs = new Set();
  for (let i = 0; i < data.specimens.length; i += 1) {
    const s = data.specimens[i];
    const p = `specimens[${i}]`;
    if (!isPlainObject(s)) return `${p} must be an object.`;

    const specErr = hasExactAllowedKeys(
      s,
      [
        "id",
        "slug",
        "capturedAt",
        "curatedAt",
        "location",
        "taxonomy",
        "camera",
        "framing",
        "images",
        "captureCount",
      ],
      ["notes", "ml"]
    );
    if (specErr) return `${p} ${specErr}.`;

    if (
      typeof s.id !== "string" ||
      !/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(s.id)
    ) {
      return `${p}.id must be a UUID string.`;
    }
    if (typeof s.slug !== "string" || !/^[a-z0-9-]+$/.test(s.slug)) {
      return `${p}.slug is invalid.`;
    }
    if (seenSlugs.has(s.slug)) {
      return `Duplicate slug: ${s.slug}.`;
    }
    seenSlugs.add(s.slug);

    if (!isIsoDateTimeString(s.capturedAt)) {
      return `${p}.capturedAt is invalid.`;
    }
    if (!isIsoDateTimeString(s.curatedAt)) {
      return `${p}.curatedAt is invalid.`;
    }
    if (!Number.isInteger(s.captureCount) || s.captureCount < 1) {
      return `${p}.captureCount must be >= 1.`;
    }
    if (Object.prototype.hasOwnProperty.call(s, "notes") && !isNullableString(s.notes)) {
      return `${p}.notes must be string or null.`;
    }

    // Location
    if (!isPlainObject(s.location)) return `${p}.location must be an object.`;
    const locErr = hasExactAllowedKeys(
      s.location,
      ["buurtCode", "buurtName", "wijkName", "stadsdeelName", "outsideAmsterdam"],
      ["latitude", "longitude"]
    );
    if (locErr) return `${p}.location ${locErr}.`;
    if (
      !isNullableString(s.location.buurtCode) ||
      !isNullableString(s.location.buurtName) ||
      !isNullableString(s.location.wijkName) ||
      !isNullableString(s.location.stadsdeelName) ||
      typeof s.location.outsideAmsterdam !== "boolean"
    ) {
      return `${p}.location fields are invalid.`;
    }
    if (
      Object.prototype.hasOwnProperty.call(s.location, "latitude") &&
      (!isNullableFiniteNumber(s.location.latitude) ||
        (s.location.latitude !== null &&
          (s.location.latitude < -90 || s.location.latitude > 90)))
    ) {
      return `${p}.location.latitude is invalid.`;
    }
    if (
      Object.prototype.hasOwnProperty.call(s.location, "longitude") &&
      (!isNullableFiniteNumber(s.location.longitude) ||
        (s.location.longitude !== null &&
          (s.location.longitude < -180 || s.location.longitude > 180)))
    ) {
      return `${p}.location.longitude is invalid.`;
    }

    // Taxonomy
    if (!isPlainObject(s.taxonomy)) return `${p}.taxonomy must be an object.`;
    const taxErr = hasExactAllowedKeys(
      s.taxonomy,
      ["bikeBrand", "bagOrigin", "bagType", "bagColor", "integrity"],
      ["bikeState", "saddleFacing"]
    );
    if (taxErr) return `${p}.taxonomy ${taxErr}.`;
    for (const key of [
      "bikeBrand",
      "bagOrigin",
      "bagType",
      "bagColor",
      "integrity",
      "bikeState",
      "saddleFacing",
    ]) {
      if (
        Object.prototype.hasOwnProperty.call(s.taxonomy, key) &&
        !isNullableString(s.taxonomy[key])
      ) {
        return `${p}.taxonomy.${key} must be string or null.`;
      }
    }

    // Camera
    if (!isPlainObject(s.camera)) return `${p}.camera must be an object.`;
    const camErr = hasExactAllowedKeys(s.camera, [
      "profile",
      "cameraModel",
      "lensModel",
      "focalLength35mm",
      "digitalZoomRatio",
    ]);
    if (camErr) return `${p}.camera ${camErr}.`;
    if (
      !CAMERA_PROFILES.has(s.camera.profile) ||
      !isNullableString(s.camera.cameraModel) ||
      !isNullableString(s.camera.lensModel)
    ) {
      return `${p}.camera fields are invalid.`;
    }
    if (
      s.camera.focalLength35mm !== null &&
      (!Number.isInteger(s.camera.focalLength35mm) || s.camera.focalLength35mm < 1)
    ) {
      return `${p}.camera.focalLength35mm is invalid.`;
    }
    if (
      s.camera.digitalZoomRatio !== null &&
      (typeof s.camera.digitalZoomRatio !== "number" ||
        !Number.isFinite(s.camera.digitalZoomRatio) ||
        s.camera.digitalZoomRatio < 0)
    ) {
      return `${p}.camera.digitalZoomRatio is invalid.`;
    }

    // Framing
    if (!isPlainObject(s.framing)) return `${p}.framing must be an object.`;
    const frameErr = hasExactAllowedKeys(s.framing, [
      "aspectRatio",
      "rotationDegrees",
      "effectiveLongEdgePx",
      "belowResolutionFloor",
    ]);
    if (frameErr) return `${p}.framing ${frameErr}.`;
    if (
      !ASPECT_RATIOS.has(s.framing.aspectRatio) ||
      typeof s.framing.rotationDegrees !== "number" ||
      !Number.isFinite(s.framing.rotationDegrees) ||
      s.framing.rotationDegrees < -15 ||
      s.framing.rotationDegrees > 15 ||
      !Number.isInteger(s.framing.effectiveLongEdgePx) ||
      s.framing.effectiveLongEdgePx < 1 ||
      typeof s.framing.belowResolutionFloor !== "boolean"
    ) {
      return `${p}.framing fields are invalid.`;
    }

    // Images
    if (!isPlainObject(s.images)) return `${p}.images must be an object.`;
    const imgErr = hasExactAllowedKeys(s.images, [
      "master",
      "w1600",
      "w800",
      "width",
      "height",
    ]);
    if (imgErr) return `${p}.images ${imgErr}.`;
    if (
      typeof s.images.master !== "string" ||
      s.images.master.length === 0 ||
      typeof s.images.w1600 !== "string" ||
      s.images.w1600.length === 0 ||
      typeof s.images.w800 !== "string" ||
      s.images.w800.length === 0 ||
      !Number.isInteger(s.images.width) ||
      s.images.width < 1 ||
      !Number.isInteger(s.images.height) ||
      s.images.height < 1
    ) {
      return `${p}.images fields are invalid.`;
    }

    // Optional ML metadata
    if (Object.prototype.hasOwnProperty.call(s, "ml") && s.ml !== null) {
      if (!isPlainObject(s.ml)) return `${p}.ml must be an object or null.`;
      const mlErr = hasExactAllowedKeys(
        s.ml,
        [
          "bagOriginSource",
          "bagOriginConfidence",
          "bagColorSource",
          "bikeBrandSource",
          "dominantColorHex",
          "embeddingX",
          "embeddingY",
          "ocrTokens",
        ],
        ["saddleFacingSource", "subjectFrameCoverage", "gridReady"]
      );
      if (mlErr) return `${p}.ml ${mlErr}.`;
      for (const srcKey of ["bagOriginSource", "bagColorSource", "bikeBrandSource", "saddleFacingSource"]) {
        if (
          Object.prototype.hasOwnProperty.call(s.ml, srcKey) &&
          s.ml[srcKey] !== null &&
          !LABEL_SOURCES.has(s.ml[srcKey])
        ) {
          return `${p}.ml.${srcKey} is invalid.`;
        }
      }
      if (!isNullableUnitNumber(s.ml.bagOriginConfidence)) {
        return `${p}.ml.bagOriginConfidence is invalid.`;
      }
      if (
        Object.prototype.hasOwnProperty.call(s.ml, "subjectFrameCoverage") &&
        !isNullableUnitNumber(s.ml.subjectFrameCoverage)
      ) {
        return `${p}.ml.subjectFrameCoverage is invalid.`;
      }
      if (
        s.ml.dominantColorHex !== null &&
        (typeof s.ml.dominantColorHex !== "string" || !/^#[0-9a-fA-F]{6}$/.test(s.ml.dominantColorHex))
      ) {
        return `${p}.ml.dominantColorHex is invalid.`;
      }
      if (!isNullableUnitNumber(s.ml.embeddingX) || !isNullableUnitNumber(s.ml.embeddingY)) {
        return `${p}.ml embeddings are invalid.`;
      }
      if (Object.prototype.hasOwnProperty.call(s.ml, "gridReady") && typeof s.ml.gridReady !== "boolean") {
        return `${p}.ml.gridReady is invalid.`;
      }
      if (!Array.isArray(s.ml.ocrTokens) || !s.ml.ocrTokens.every((tok) => typeof tok === "string")) {
        return `${p}.ml.ocrTokens is invalid.`;
      }
    }
  }

  return null;
}

async function verifyPublishAuth(request, env) {
  const configured = typeof env.DRY_PUBLISH_TOKEN === "string" ? env.DRY_PUBLISH_TOKEN.trim() : "";
  if (configured.length < 16) {
    return jsonResponse(
      { error: "Publish endpoint is not configured on the server." },
      503
    );
  }

  const authHeader = request.headers.get("Authorization") || "";
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  const provided = match ? match[1].trim() : "";
  if (!provided) {
    return jsonResponse({ error: "Missing bearer token." }, 401);
  }

  const encoder = new TextEncoder();
  const [providedHash, expectedHash] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(provided)),
    crypto.subtle.digest("SHA-256", encoder.encode(configured)),
  ]);

  if (!crypto.subtle.timingSafeEqual(providedHash, expectedHash)) {
    return jsonResponse({ error: "Invalid bearer token." }, 401);
  }

  return null;
}

const BOOK_SESSION_COOKIE = "dry_book_session";
const MAX_BOOK_PLAN_BYTES = 2 * 1024 * 1024;

async function sha256Hex(value) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function timingSafeStringEqual(a, b) {
  const encoder = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(a)),
    crypto.subtle.digest("SHA-256", encoder.encode(b)),
  ]);
  return crypto.subtle.timingSafeEqual(hashA, hashB);
}

function readCookie(request, name) {
  const header = request.headers.get("Cookie") || "";
  for (const part of header.split(";")) {
    const idx = part.indexOf("=");
    if (idx < 0) continue;
    const key = part.slice(0, idx).trim();
    if (key === name) {
      return part.slice(idx + 1).trim();
    }
  }
  return "";
}

async function hasValidBookSession(request, env) {
  const configured = typeof env.DRY_PUBLISH_TOKEN === "string" ? env.DRY_PUBLISH_TOKEN.trim() : "";
  if (configured.length < 16) return false;

  const authHeader = request.headers.get("Authorization") || "";
  const bearerMatch = authHeader.match(/^Bearer\s+(.+)$/i);
  if (bearerMatch && (await timingSafeStringEqual(bearerMatch[1].trim(), configured))) {
    return true;
  }

  const cookieVal = readCookie(request, BOOK_SESSION_COOKIE);
  if (!cookieVal) return false;
  const expected = await sha256Hex(`dry-book-session-v1:${configured}`);
  return timingSafeStringEqual(cookieVal, expected);
}

function renderBookLoginHtml(hasError) {
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex, nofollow">
  <title>Book editor | ${escapeHtml(siteCopy.siteName)}</title>
  <style>
    :root { color-scheme: light dark; --bg: #fafafa; --surface: #fff; --ink: #111; --muted: #6b6b6b; --line: #e2e2e2; }
    @media (prefers-color-scheme: dark) { :root { --bg: #0b0b0b; --surface: #161616; --ink: #ededed; --muted: #8a8a8a; --line: #2a2a2a; } }
    * { box-sizing: border-box; }
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: var(--bg); color: var(--ink); font: 14px/1.5 ui-sans-serif, system-ui, sans-serif; padding: 24px; }
    main { width: 100%; max-width: 360px; border: 1px solid var(--line); background: var(--surface); padding: 28px; }
    h1 { margin: 0 0 6px; font-size: 18px; font-weight: 600; letter-spacing: -0.01em; }
    p { margin: 0 0 20px; font-size: 13px; color: var(--muted); }
    label { display: block; font: 10px/1 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.14em; text-transform: uppercase; color: var(--muted); margin-bottom: 6px; }
    input { width: 100%; border: 0; border-bottom: 1px solid var(--line); background: transparent; color: var(--ink); padding: 6px 0; font-size: 14px; outline: none; }
    input:focus { border-bottom-color: var(--ink); }
    button { margin-top: 18px; width: 100%; border: 1px solid var(--line); background: transparent; color: var(--ink); padding: 9px 12px; font: 11px/1 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.12em; text-transform: uppercase; cursor: pointer; }
    button:hover { border-color: var(--ink); }
    .err { margin-top: 12px; font: 11px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--ink); }
  </style>
</head>
<body>
  <main>
    <h1>Book editor</h1>
    <p>Enter your Dry publish token to unlock the layout editor and R2 cloud sync.</p>
    <form method="POST" action="/api/book-auth">
      <label for="token">Publish token</label>
      <input id="token" name="token" type="password" autocomplete="current-password" required autofocus>
      <button type="submit">Unlock</button>
    </form>
    ${hasError ? '<p class="err" role="alert">Invalid token. Try again.</p>' : ""}
  </main>
</body>
</html>`;
}

async function readLiveBundle(env) {
  if (!env.MEDIA) {
    const bundle = emptyBundleManifest();
    return {
      exists: false,
      etag: '"empty-v1"',
      rawText: JSON.stringify(bundle, null, 2),
      bundle,
    };
  }

  const obj = await env.MEDIA.get("data/specimens.json");
  if (!obj) {
    const bundle = emptyBundleManifest();
    return {
      exists: false,
      etag: '"empty-v1"',
      rawText: JSON.stringify(bundle, null, 2),
      bundle,
    };
  }

  const rawText = await obj.text();
  try {
    const parsed = JSON.parse(rawText);
    return {
      exists: true,
      etag: obj.httpEtag || '"live-v1"',
      rawText,
      bundle: parsed,
    };
  } catch {
    const bundle = emptyBundleManifest();
    return {
      exists: false,
      etag: '"empty-v1"',
      rawText: JSON.stringify(bundle, null, 2),
      bundle,
    };
  }
}

async function loadInternalAssetJson(env, assetPath, requestUrl, fallbackValue) {
  if (!env.ASSETS) return fallbackValue;
  try {
    const assetUrl = new URL(assetPath, requestUrl);
    const res = await env.ASSETS.fetch(new Request(assetUrl.toString()));
    if (!res.ok) return fallbackValue;
    return await res.json();
  } catch {
    return fallbackValue;
  }
}

function labelFor(value, list, locale = "en") {
  if (!value) return getUiCopy(locale).specimen.unknown;
  const match = (list || []).find(
    (item) => String(item.id || "").toLowerCase() === String(value).toLowerCase()
  );
  const englishLabel = match ? match.label : value;
  return translateTaxonomyLabel(match?.id ?? value, englishLabel, locale);
}

const TIME_OF_DAY_LABELS = {
  morning: "Morning",
  afternoon: "Afternoon",
  evening: "Evening",
  night: "Night",
};

function timeOfDayLabel(bucket, locale = "en") {
  const base = TIME_OF_DAY_LABELS[bucket] || bucket;
  return translateTaxonomyLabel(bucket, base, locale);
}

const amsterdamHourFormatter = new Intl.DateTimeFormat("en-GB", {
  hour: "numeric",
  hour12: false,
  timeZone: "Europe/Amsterdam",
});

function timeOfDayFor(capturedAt) {
  const date = new Date(capturedAt);
  if (Number.isNaN(date.getTime())) return null;
  const hour = Number(amsterdamHourFormatter.format(date)) % 24;
  if (Number.isNaN(hour)) return null;
  if (hour >= 6 && hour < 12) return "morning";
  if (hour >= 12 && hour < 18) return "afternoon";
  if (hour >= 18 && hour < 22) return "evening";
  return "night";
}

function formatNeighborhood(specimen, locale = "en") {
  if (specimen.location?.outsideAmsterdam) {
    return (
      specimen.location.buurtName?.trim() ||
      getUiCopy(locale).specimen.outsideAmsterdam
    );
  }
  return (
    specimen.location?.wijkName?.trim() ||
    specimen.location?.buurtName?.trim() ||
    specimen.location?.stadsdeelName?.trim() ||
    "Amsterdam"
  );
}

function publicSpecimenKey(specimen) {
  const hex = String(specimen?.id || "")
    .toLowerCase()
    .replace(/[^a-f0-9]/g, "");
  return hex.length >= 8 ? hex.slice(0, 8) : String(specimen?.slug || "");
}

function formatTaxonomySummary(specimen, taxonomy, separator = " / ", locale = "en") {
  const originRaw = String(specimen?.taxonomy?.bagOrigin || "").trim();
  const brandRaw = String(specimen?.taxonomy?.bikeBrand || "").trim();
  const parts = [];
  if (originRaw) {
    parts.push(labelFor(originRaw, taxonomy.bagOrigin, locale));
  }
  if (brandRaw) {
    parts.push(labelFor(brandRaw, taxonomy.bikeBrand, locale));
  }
  return parts.length > 0 ? parts.join(separator) : null;
}

function formatSpecimenAlt(specimen, taxonomy, locale = "en") {
  const place = formatNeighborhood(specimen, locale);
  const originRaw = String(specimen?.taxonomy?.bagOrigin || "").trim();
  const brandRaw = String(specimen?.taxonomy?.bikeBrand || "").trim();
  const origin = originRaw ? labelFor(originRaw, taxonomy.bagOrigin, locale) : null;
  const brand = brandRaw ? labelFor(brandRaw, taxonomy.bikeBrand, locale) : null;

  if (locale === "nl") {
    if (origin && brand) {
      return `${origin}-tasje op een ${brand} elektrische fiets in ${place}`;
    }
    if (origin) {
      return `${origin}-tasje op een elektrische fiets in ${place}`;
    }
    if (brand) {
      return `Bedekt zadel van een ${brand} elektrische fiets in ${place}`;
    }
    return `Bedekt zadel van een elektrische fiets in ${place}`;
  }

  if (origin && brand) {
    return `${origin} bag on ${brand} electric bike in ${place}`;
  }
  if (origin) {
    return `${origin} bag on electric bike in ${place}`;
  }
  if (brand) {
    return `Covered ${brand} electric bike saddle in ${place}`;
  }
  return `Covered electric bike saddle in ${place}`;
}

function sortSpecimensNewest(specimens) {
  return [...(specimens || [])].sort((a, b) => {
    const byDate = String(b.capturedAt || "").localeCompare(String(a.capturedAt || ""));
    return byDate !== 0 ? byDate : String(a.id || "").localeCompare(String(b.id || ""));
  });
}

function findSpecimenIndexByKey(specimens, rawKey) {
  const key = String(rawKey || "").toLowerCase();
  return specimens.findIndex(
    (item) =>
      publicSpecimenKey(item) === key ||
      String(item.id || "").toLowerCase() === key ||
      String(item.slug || "").toLowerCase() === key
  );
}

function plausiblePageUrl(raw) {
  let url;
  try {
    url = new URL(String(raw));
  } catch {
    return null;
  }
  if (
    url.hostname !== PLAUSIBLE_DOMAIN &&
    url.hostname !== `www.${PLAUSIBLE_DOMAIN}` &&
    url.hostname !== "localhost"
  ) {
    return null;
  }
  const keep = new URLSearchParams();
  for (const [k, v] of url.searchParams) {
    if ((k === "ref" || k.startsWith("utm_")) && v.length <= 100) {
      keep.append(k, v);
    }
  }
  const query = keep.toString();
  return `https://${PLAUSIBLE_DOMAIN}${url.pathname}${query ? `?${query}` : ""}`;
}

function plausibleReferrer(raw) {
  try {
    return new URL(raw).origin;
  } catch {
    return undefined;
  }
}

function parsePlausiblePayload(body) {
  if (!body || typeof body !== "object") return null;
  const name = body.n ?? body.name;
  const url = plausiblePageUrl(body.u ?? body.url);
  if (!url || typeof name !== "string" || name.length === 0 || name.length > 64) {
    return null;
  }
  let props = body.p ?? body.props ?? {};
  if (typeof props === "string") {
    try {
      props = JSON.parse(props);
    } catch {
      return null;
    }
  }
  if (!props || typeof props !== "object" || Array.isArray(props)) return null;
  const entries = Object.entries(props);
  if (entries.length > 5) return null;
  const cleanProps = {};
  for (const [key, value] of entries) {
    if (typeof value !== "string" || key.length > 40 || value.length > 100) return null;
    cleanProps[key] = value;
  }
  const referrer =
    typeof (body.r ?? body.referrer) === "string"
      ? plausibleReferrer(body.r ?? body.referrer)
      : undefined;
  return {
    name,
    url,
    domain: PLAUSIBLE_DOMAIN,
    ...(referrer ? { referrer } : {}),
    ...(entries.length > 0 ? { props: cleanProps } : {}),
  };
}

async function handlePlausibleScript(request) {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return new Response(null, { status: 405, headers: { allow: "GET, HEAD" } });
  }
  const upstream = await fetch(PLAUSIBLE_SCRIPT_URL, {
    cf: { cacheTtl: 86400, cacheEverything: true },
  }).catch(() => null);
  if (!upstream || !upstream.ok) {
    return new Response(null, { status: 502 });
  }
  return withSecurityHeaders(
    new Response(request.method === "HEAD" ? null : upstream.body, {
      status: 200,
      headers: {
        "Content-Type": "application/javascript; charset=utf-8",
        "Cache-Control": "public, max-age=86400",
      },
    })
  );
}

async function handlePlausibleEvent(request, ctx) {
  if (request.method !== "POST") {
    return new Response(null, { status: 405, headers: { allow: "POST" } });
  }
  if (request.headers.get("dnt") === "1" || request.headers.get("sec-gpc") === "1") {
    return new Response(null, { status: 202, headers: { "cache-control": "no-store" } });
  }
  const length = Number(request.headers.get("content-length") ?? 0);
  if (length > 4096) {
    return new Response(null, { status: 413 });
  }
  let body;
  try {
    const raw = await request.text();
    if (raw.length > 4096) return new Response(null, { status: 413 });
    body = JSON.parse(raw);
  } catch {
    return new Response(null, { status: 400 });
  }
  const event = parsePlausiblePayload(body);
  if (!event) {
    return new Response(null, { status: 400 });
  }
  const userAgent = request.headers.get("user-agent") ?? "";
  const headers = {
    "content-type": "application/json",
    "user-agent": userAgent,
  };
  const ip = request.headers.get("cf-connecting-ip");
  if (ip) {
    headers["x-forwarded-for"] = ip;
  }
  const send = fetch(PLAUSIBLE_EVENT_URL, {
    method: "POST",
    headers,
    body: JSON.stringify(event),
  }).catch(() => {});
  if (ctx && typeof ctx.waitUntil === "function") {
    ctx.waitUntil(send);
  } else {
    await send;
  }
  return new Response(null, {
    status: 202,
    headers: { "cache-control": "no-store" },
  });
}

function redirectPermanent(locationUrl) {
  return withSecurityHeaders(
    new Response(null, {
      status: 301,
      headers: {
        Location: locationUrl,
        "Cache-Control": "public, max-age=0, must-revalidate",
      },
    }),
    { includeVaryAccept: true }
  );
}

function buildIndexMarkdown(bundle, taxonomy, origin, locale = "en") {
  const copy = getSiteCopy(locale);
  const specimens = sortSpecimensNewest(bundle.specimens);
  const totalLabel = locale === "nl" ? "Totaal platen" : "Total plates";
  return [
    `# ${copy.siteName}`,
    "",
    copy.home.intro,
    "",
    `${totalLabel}: ${specimens.length}`,
    "",
    ...specimens.slice(0, 50).map((s) => {
      const place = formatNeighborhood(s, locale);
      const capturedDay = String(s.capturedAt || "").slice(0, 10);
      const key = publicSpecimenKey(s);
      const summary = formatTaxonomySummary(s, taxonomy, " | ", locale);
      const mdPath = localizePath(`/specimen/${key}.md`, locale);
      return `- [${place} (${capturedDay})](${origin}${mdPath})${summary ? `: ${summary}` : ""}`;
    }),
    "",
  ].join("\n");
}

function buildMapMarkdown(bundle, locale = "en") {
  const copy = getSiteCopy(locale);
  const specimens = bundle.specimens || [];
  const label = locale === "nl" ? "Platen" : "Plates";
  return [
    `# ${copy.siteName}: ${copy.map.heading}`,
    "",
    copy.map.intro,
    "",
    `${label}: ${specimens.length}`,
    "",
  ].join("\n");
}

function buildPrintMarkdown(bundle, locale = "en") {
  const copy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const specimens = bundle.specimens || [];
  const label = locale === "nl" ? "Platen" : "Plates";
  return [
    `# ${ui.print.volumeHeading(copy.siteName)}`,
    "",
    ui.print.intro,
    "",
    copy.printWaitlist.body,
    "",
    `${label}: ${specimens.length}`,
    "",
  ].join("\n");
}

function formatTagWithSource(value, list, source, confidence = null, locale = "en") {
  const base = labelFor(value, list, locale);
  if (!value || source !== "model") return base;
  const modelWord = getUiCopy(locale).specimen.modelWord;
  if (typeof confidence === "number" && Number.isFinite(confidence)) {
    return `${base} (${modelWord}, ${Math.round(confidence * 100)}%)`;
  }
  return `${base} (${modelWord})`;
}

function buildPrintsMarkdown(grids, origin, locale = "en") {
  const ui = getUiCopy(locale);
  const released = grids.filter((grid) => grid.print === true);
  return [
    `# ${ui.prints.heading}`,
    "",
    ui.prints.intro,
    "",
    ...(released.length === 0
      ? [ui.prints.empty]
      : released.map(
          (grid) =>
            `- [${ui.grid.title(grid.number)}](${origin}${localizePath(`/grid/${grid.id}`, locale)}): €${priceOf(grid)}, ${grid.sold ? ui.prints.sold : ui.prints.available}`
        )),
    "",
  ].join("\n");
}

function buildAboutMarkdown(bundle, locale = "en") {
  const copy = getSiteCopy(locale);
  const specimens = bundle.specimens || [];
  const summary = bundle.mlSummary;
  const lines = [
    `# ${copy.about.heading}`,
    "",
    copy.about.lead,
    "",
    copy.about.system,
    "",
    `[${copy.about.storyLink}](${copy.about.storyUrl})`,
    "",
    `${locale === "nl" ? "Platen" : "Plates"}: ${specimens.length}`,
  ];
  if (summary) {
    if (locale === "nl") {
      const bikeUnit = summary.handLabeledBagOriginCount === 1 ? "fiets" : "fietsen";
      lines.push(
        `Model: ${summary.modelName}`,
        `Handmatig gelabeld: ${summary.handLabeledBagOriginCount} ${bikeUnit} over ${summary.distinctBagBrandsTrained} merken`,
        `Automatisch ingedeelde tasherkomst: ${summary.modelClassifiedBagOriginCount}`,
        `Automatisch ingedeelde taskleuren: ${summary.modelClassifiedBagColorCount}`
      );
      if (typeof summary.leaveOneOutAccuracy === "number") {
        lines.push(
          `Gemeten nauwkeurigheid: ${Math.round(summary.leaveOneOutAccuracy * 100)}% (${summary.leaveOneOutCorrectCount}/${summary.leaveOneOutEvaluatedCount} leave-one-out)`
        );
      }
    } else {
      const bikeUnit = summary.handLabeledBagOriginCount === 1 ? "bike" : "bikes";
      lines.push(
        `Model: ${summary.modelName}`,
        `Trained by hand: ${summary.handLabeledBagOriginCount} ${bikeUnit} across ${summary.distinctBagBrandsTrained} brands`,
        `Auto-classified bag origins: ${summary.modelClassifiedBagOriginCount}`,
        `Auto-classified bag colors: ${summary.modelClassifiedBagColorCount}`
      );
      if (typeof summary.leaveOneOutAccuracy === "number") {
        lines.push(
          `Measured accuracy: ${Math.round(summary.leaveOneOutAccuracy * 100)}% (${summary.leaveOneOutCorrectCount}/${summary.leaveOneOutEvaluatedCount} leave-one-out)`
        );
      }
    }
  }
  lines.push("");
  return lines.join("\n");
}

function buildSpecimenMarkdown(s, taxonomy, locale = "en", weatherDays = null) {
  const ui = getUiCopy(locale).specimen;
  const place = formatNeighborhood(s, locale);
  const capturedDay = String(s.capturedAt || "").slice(0, 10);
  const weatherEntry = weatherDays && capturedDay ? weatherDays[capturedDay] : null;
  const timeBucket = timeOfDayFor(s.capturedAt);
  const bikeStateOptions = taxonomy.bikeState || FALLBACK_TAXONOMY.bikeState;
  const saddleFacingOptions = taxonomy.saddleFacing || FALLBACK_TAXONOMY.saddleFacing;
  const neighborhood =
    [s.location?.stadsdeelName, s.location?.wijkName, s.location?.buurtName]
      .filter(Boolean)
      .join(" / ") || ui.outsideAmsterdam;
  return [
    `# ${place} (${capturedDay})`,
    "",
    `- ${ui.rows.captured}: ${s.capturedAt}`,
    timeBucket ? `- ${ui.rows.timeOfDay}: ${timeOfDayLabel(timeBucket, locale)}` : null,
    weatherEntry
      ? `- ${locale === "nl" ? "Weer" : "Weather"}: ${formatWeatherLabel(weatherEntry, locale)}`
      : null,
    `- ${ui.rows.neighborhood}: ${neighborhood}`,
    `- ${ui.rows.bikeBrand}: ${labelFor(s.taxonomy?.bikeBrand, taxonomy.bikeBrand, locale)}`,
    `- ${ui.rows.bagOrigin}: ${labelFor(s.taxonomy?.bagOrigin, taxonomy.bagOrigin, locale)}`,
    `- ${ui.rows.bagColor}: ${labelFor(s.taxonomy?.bagColor, taxonomy.bagColor, locale)}`,
    s.taxonomy?.bikeState
      ? `- ${ui.rows.bikeState}: ${labelFor(s.taxonomy.bikeState, bikeStateOptions, locale)}`
      : null,
    s.taxonomy?.saddleFacing
      ? `- ${ui.rows.facing}: ${labelFor(s.taxonomy.saddleFacing, saddleFacingOptions, locale)}`
      : null,
    `- ${ui.rows.cameraProfile}: ${labelFor(s.camera?.profile, taxonomy.cameraProfile, locale)}`,
    s.notes ? `- ${ui.notes}: ${s.notes}` : null,
    "",
  ]
    .filter((line) => line !== null)
    .join("\n");
}

function buildSitemapXml(bundle, origin) {
  const specimens = sortSpecimensNewest(bundle.specimens);
  const routes = [
    "/",
    "/map",
    "/about",
    "/print",
    "/prints",
    "/nl",
    "/nl/map",
    "/nl/about",
    "/nl/print",
    "/nl/prints",
    ...specimens.flatMap((s) => {
      const key = publicSpecimenKey(s);
      return [`/specimen/${key}`, `/nl/specimen/${key}`];
    }),
  ];
  const entries = routes
    .map((route) => `  <url>\n    <loc>${escapeHtml(origin + route)}</loc>\n  </url>`)
    .join("\n");
  return `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${entries}\n</urlset>\n`;
}

const FEED_LIMIT = 50;

// RSS 2.0 feed of the newest sightings, built from the live bundle.
function buildFeedXml(bundle, taxonomy, origin) {
  const specimens = sortSpecimensNewest(bundle.specimens).slice(0, FEED_LIMIT);
  const items = specimens
    .map((s) => {
      const url = `${origin}/specimen/${publicSpecimenKey(s)}`;
      const place = formatNeighborhood(s);
      const day = String(s.capturedAt || "").slice(0, 10);
      const alt = formatSpecimenAlt(s, taxonomy);
      const img = `${origin}/media/${String(s.images?.w800 || "").replace(/^\/+/, "")}`;
      const pubDate = new Date(s.capturedAt).toUTCString();
      const body = `<p><img src="${escapeHtml(img)}" alt="${escapeHtml(alt)}"></p><p>${escapeHtml(alt)}.</p>`;
      return [
        "    <item>",
        `      <title>${escapeHtml(`${place}, ${day}`)}</title>`,
        `      <link>${escapeHtml(url)}</link>`,
        `      <guid isPermaLink="true">${escapeHtml(url)}</guid>`,
        `      <pubDate>${pubDate}</pubDate>`,
        `      <description>${escapeHtml(body)}</description>`,
        "    </item>",
      ].join("\n");
    })
    .join("\n");
  const lastBuild = new Date(bundle.exportedAt || Date.now()).toUTCString();
  return `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
  <channel>
    <title>${escapeHtml(siteCopy.siteName)}</title>
    <link>${escapeHtml(origin)}/</link>
    <atom:link href="${escapeHtml(origin)}/feed.xml" rel="self" type="application/rss+xml"/>
    <description>${escapeHtml(siteCopy.home.description)}</description>
    <language>en</language>
    <lastBuildDate>${lastBuild}</lastBuildDate>
${items}
  </channel>
</rss>
`;
}

function buildRobotsTxt(origin) {
  return `User-agent: *\nAllow: /\nDisallow: /specimen/_empty\nDisallow: /api/\n\nSitemap: ${origin}/sitemap.xml\n# Agent index: ${origin}/llms.txt\n`;
}

function buildLlmsTxt(bundle, origin) {
  const specimens = bundle.specimens || [];
  return [
    `# ${siteCopy.siteName}`,
    "",
    `> ${siteCopy.home.description}`,
    "",
    "## Pages",
    "",
    `- [Archive grid](${origin}/index.md): ${specimens.length} plates`,
    `- [Amsterdam map](${origin}/map.md): ${siteCopy.map.description}`,
    `- [Prints](${origin}/prints.md): ${getUiCopy("en").prints.description}`,
    `- [About](${origin}/about.md): ${siteCopy.about.description}`,
    `- [RSS feed](${origin}/feed.xml): the newest sightings`,
    "",
  ].join("\n");
}

function buildLlmsFullTxt(bundle, taxonomy, origin) {
  const indexMd = buildIndexMarkdown(bundle, taxonomy, origin);
  const mapMd = buildMapMarkdown(bundle);
  const aboutMd = buildAboutMarkdown(bundle);
  const fullDocs = [indexMd, "---", mapMd, "---", aboutMd];
  for (const s of sortSpecimensNewest(bundle.specimens)) {
    fullDocs.push("---", buildSpecimenMarkdown(s, taxonomy));
  }
  return fullDocs.join("\n");
}

// WhatsApp drops a link preview whose image is over about 300 KB.
const SHARE_IMAGE_MAX_BYTES = 300_000;
const SITE_SHARE_CARD = { path: "/og/index.jpg", width: 1200, height: 630, alt: siteCopy.home.ogAlt };

// A sighting page shares its own 800px plate when that file is small enough,
// and the site's share card otherwise.
async function pickShareImage(env, specimen) {
  const rel = String(specimen?.images?.w800 || "").replace(/^\/+/, "");
  if (!rel || !env.MEDIA) return SITE_SHARE_CARD;
  try {
    const head = await env.MEDIA.head(rel);
    if (!head || head.size > SHARE_IMAGE_MAX_BYTES) return SITE_SHARE_CARD;
  } catch {
    return SITE_SHARE_CARD;
  }
  const rawW = Number(specimen.images?.width) || 1280;
  const rawH = Number(specimen.images?.height) || 1600;
  return { path: `/media/${rel}`, width: 800, height: Math.round((800 * rawH) / rawW), alt: null };
}

function renderSiteHeader({ locale, enPath, nlPath, plateCount }) {
  const copy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const enSwitchClass =
    locale === "en"
      ? "font-medium text-[var(--ink-primary)]"
      : "transition-colors hover:text-[var(--ink-primary)]";
  const nlSwitchClass =
    locale === "nl"
      ? "font-medium text-[var(--ink-primary)]"
      : "transition-colors hover:text-[var(--ink-primary)]";
  return `    <header class="border-b border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div class="page-column flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-5 py-4">
        <div class="flex min-w-0 items-baseline gap-3 sm:gap-4">
          <a href="${escapeHtml(localizePath("/", locale))}" class="text-lg font-semibold tracking-tight text-[var(--ink-primary)]">${escapeHtml(copy.siteName)}</a>
          <span class="mono-meta text-xs text-[var(--ink-muted)]">${escapeHtml(ui.nav.platesCount(plateCount))}</span>
        </div>
        <nav aria-label="${escapeHtml(ui.nav.primaryAria)}" class="flex items-center gap-4 text-sm text-[var(--ink-muted)] sm:gap-6">
          <a href="${escapeHtml(localizePath("/prints", locale))}" class="transition-colors hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.prints)}</a>
          <a href="${escapeHtml(localizePath("/", locale))}" class="transition-colors hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.archive)}</a>
          <a href="${escapeHtml(localizePath("/map", locale))}" class="transition-colors hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.map)}</a>
          <a href="${escapeHtml(localizePath("/about", locale))}" class="transition-colors hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.about)}</a>
          <span aria-label="${escapeHtml(ui.nav.languageSwitcherAria)}" class="mono-meta flex items-center gap-1.5 border-l border-[var(--line-hairline)] pl-3 text-xs sm:pl-4">
            <a href="${escapeHtml(enPath)}" hreflang="en" lang="en"${locale === "en" ? ' aria-current="page"' : ""} class="${enSwitchClass}">EN</a>
            <span aria-hidden="true" class="text-[var(--line-hairline)]">/</span>
            <a href="${escapeHtml(nlPath)}" hreflang="nl" lang="nl"${locale === "nl" ? ' aria-current="page"' : ""} class="${nlSwitchClass}">NL</a>
          </span>
        </nav>
      </div>
    </header>`;
}

function renderSiteFooter({ locale, exportedDay }) {
  const copy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  return `    <footer class="border-t border-[var(--line-hairline)] bg-[var(--bg-paper)]">
      <div class="page-column flex flex-wrap items-center justify-between gap-4 px-5 py-6 text-xs text-[var(--ink-muted)]">
        <p>${escapeHtml(copy.footerLine)}</p>
        <div class="mono-meta flex flex-wrap items-center gap-x-4 gap-y-2">
          <span>${escapeHtml(ui.footer.updated(exportedDay))}</span>
          <a href="${escapeHtml(copy.authorUrl)}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">${escapeHtml(copy.authorName)}</a>
          <a href="${escapeHtml(copy.instagramUrl)}" target="_blank" rel="noopener noreferrer" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">Instagram (${escapeHtml(copy.instagramHandle)})</a>
          <a href="${escapeHtml(copy.repoUrl)}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">GitHub</a>
          <a href="${escapeHtml(localizePath("/about", locale))}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">${escapeHtml(ui.footer.about)}</a>
          <a href="${escapeHtml(localizePath("/print", locale))}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">${escapeHtml(copy.printWaitlist.link)}</a>
          <a href="${escapeHtml(contactHref())}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">${escapeHtml(copy.contactLink)}</a>
          <a href="/feed.xml" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">RSS</a>
          <a href="/llms.txt" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">llms.txt</a>
        </div>
      </div>
    </footer>`;
}

function renderSpecimenHtml({
  bundle,
  specimen,
  index,
  specimens: orderedSpecimens,
  taxonomy,
  stylesheets,
  origin,
  shareImage,
  locale = "en",
  weatherDays = null,
  grids = [],
}) {
  const copy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const sUi = ui.specimen;
  const specimens = Array.isArray(orderedSpecimens)
    ? orderedSpecimens
    : sortSpecimensNewest(bundle.specimens);
  const prev = index > 0 ? specimens[index - 1] : null;
  const next = index < specimens.length - 1 ? specimens[index + 1] : null;

  const key = publicSpecimenKey(specimen);
  const capturedDay = String(specimen.capturedAt || "").slice(0, 10);
  const img1600 = `/media/${String(specimen.images.w1600).replace(/^\/+/, "")}`;
  const imgMaster = `/media/${String(specimen.images.master).replace(/^\/+/, "")}`;

  const originLabel = formatTagWithSource(
    specimen.taxonomy?.bagOrigin,
    taxonomy.bagOrigin,
    specimen.ml?.bagOriginSource,
    specimen.ml?.bagOriginConfidence,
    locale
  );
  const brandLabel = formatTagWithSource(
    specimen.taxonomy?.bikeBrand,
    taxonomy.bikeBrand,
    specimen.ml?.bikeBrandSource,
    null,
    locale
  );
  const bagColorLabel = formatTagWithSource(
    specimen.taxonomy?.bagColor,
    taxonomy.bagColor,
    specimen.ml?.bagColorSource,
    null,
    locale
  );
  const bikeStateOptions = taxonomy.bikeState || FALLBACK_TAXONOMY.bikeState;
  const saddleFacingOptions = taxonomy.saddleFacing || FALLBACK_TAXONOMY.saddleFacing;
  const bikeStateLabel = specimen.taxonomy?.bikeState
    ? labelFor(specimen.taxonomy.bikeState, bikeStateOptions, locale)
    : null;
  const saddleFacingLabel = specimen.taxonomy?.saddleFacing
    ? labelFor(specimen.taxonomy.saddleFacing, saddleFacingOptions, locale)
    : null;
  const timeBucket = timeOfDayFor(specimen.capturedAt);
  const cameraProfileLabel = labelFor(specimen.camera?.profile, taxonomy.cameraProfile, locale);
  const shortPlace = formatNeighborhood(specimen, locale);
  const altText = formatSpecimenAlt(specimen, taxonomy, locale);
  const taxonomySubtitle = formatTaxonomySummary(specimen, taxonomy, sUi.onConnector, locale);

  const neighborhoodParts = [
    specimen.location?.stadsdeelName,
    specimen.location?.wijkName,
    specimen.location?.buurtName,
  ].filter(Boolean);

  const neighborhoodText =
    neighborhoodParts.length > 0 ? neighborhoodParts.join(" / ") : sUi.outsideAmsterdam;
  const hasCoords =
    typeof specimen.location?.latitude === "number" &&
    typeof specimen.location?.longitude === "number";
  const rawColorHex = specimen.ml?.dominantColorHex;
  const validColorHex =
    typeof rawColorHex === "string" && /^#[0-9a-fA-F]{6}$/.test(rawColorHex)
      ? rawColorHex
      : null;

  const filterLinkClass =
    "underline underline-offset-2 decoration-[var(--line-hairline)] hover:decoration-[var(--ink-primary)]";

  const locFacet = (values) => localizePath(buildFacetPath(values), locale);

  const neighborhoodHtml = hasCoords
    ? `${escapeHtml(neighborhoodText)} <a href="${escapeHtml(localizePath("/map", locale))}?plate=${escapeHtml(key)}" class="ml-2 ${filterLinkClass}">${escapeHtml(sUi.mapLink)}</a>`
    : escapeHtml(neighborhoodText);

  const brandHtml = specimen.taxonomy?.bikeBrand
    ? `<a href="${escapeHtml(locFacet({ brand: specimen.taxonomy.bikeBrand }))}" class="${filterLinkClass}">${escapeHtml(brandLabel)}</a>`
    : escapeHtml(brandLabel);

  const originHtml = specimen.taxonomy?.bagOrigin
    ? `<a href="${escapeHtml(locFacet({ origin: specimen.taxonomy.bagOrigin }))}" class="${filterLinkClass}">${escapeHtml(originLabel)}</a>`
    : escapeHtml(originLabel);

  const colorTextHtml = specimen.taxonomy?.bagColor
    ? `<a href="${escapeHtml(locFacet({ color: specimen.taxonomy.bagColor }))}" class="${filterLinkClass}">${escapeHtml(bagColorLabel)}</a>`
    : `<span>${escapeHtml(bagColorLabel)}</span>`;
  const colorSwatchHtml = validColorHex
    ? `<span aria-hidden="true" class="inline-block h-2 w-2 rounded-full border border-[var(--line-hairline)]" style="background-color:${escapeHtml(validColorHex)}"></span>`
    : "";
  const bagColorHtml = `<span class="inline-flex items-center justify-end gap-1.5">${colorSwatchHtml}${colorTextHtml}</span>`;

  const bikeStateHtml =
    specimen.taxonomy?.bikeState && bikeStateLabel
      ? `<a href="${escapeHtml(locFacet({ state: specimen.taxonomy.bikeState }))}" class="${filterLinkClass}">${escapeHtml(bikeStateLabel)}</a>`
      : null;

  const saddleFacingHtml =
    specimen.taxonomy?.saddleFacing && saddleFacingLabel
      ? `<a href="${escapeHtml(locFacet({ facing: specimen.taxonomy.saddleFacing }))}" class="${filterLinkClass}">${escapeHtml(saddleFacingLabel)}</a>`
      : null;

  const timeHtml = timeBucket
    ? `<a href="${escapeHtml(locFacet({ time: timeBucket }))}" class="${filterLinkClass}">${escapeHtml(timeOfDayLabel(timeBucket, locale))}</a>`
    : null;

  const weatherEntry = weatherDays && capturedDay ? weatherDays[capturedDay] : null;
  const weatherLabel = weatherEntry ? formatWeatherLabel(weatherEntry, locale) : null;

  const gridLinks = grids
    .filter((grid) => (grid.plateIds || []).includes(specimen.id))
    .map((grid) => `<a href="${escapeHtml(localizePath(`/grid/${grid.id}`, locale))}" class="underline underline-offset-2">${escapeHtml(ui.grid.title(grid.number))}</a>`)
    .join(", ");

  const rows = [
    ...(gridLinks ? [[ui.prints.partOf, gridLinks]] : []),
    [sUi.rows.captured, escapeHtml(capturedDay)],
    ...(timeHtml ? [[sUi.rows.timeOfDay, timeHtml]] : []),
    ...(weatherLabel ? [[locale === "nl" ? "Weer" : "Weather", escapeHtml(weatherLabel)]] : []),
    [sUi.rows.neighborhood, neighborhoodHtml],
    [sUi.rows.bikeBrand, brandHtml],
    [sUi.rows.bagOrigin, originHtml],
    [sUi.rows.bagColor, bagColorHtml],
    ...(bikeStateHtml ? [[sUi.rows.bikeState, bikeStateHtml]] : []),
    ...(saddleFacingHtml ? [[sUi.rows.facing, saddleFacingHtml]] : []),
    ...(Array.isArray(specimen.ml?.ocrTokens) && specimen.ml.ocrTokens.length > 0
      ? [[sUi.rows.detectedText, escapeHtml(specimen.ml.ocrTokens.slice(0, 6).join(", "))]]
      : []),
    [sUi.rows.cameraProfile, escapeHtml(cameraProfileLabel)],
    [sUi.rows.camera, escapeHtml(specimen.camera?.cameraModel || sUi.unknown)],
    [sUi.rows.lens, escapeHtml(specimen.camera?.lensModel || sUi.unknown)],
    [
      sUi.rows.focalLength,
      escapeHtml(
        specimen.camera?.focalLength35mm
          ? `${specimen.camera.focalLength35mm}mm (35mm eq)`
          : sUi.unknown
      ),
    ],
    [sUi.rows.aspectRatio, escapeHtml(String(specimen.framing?.aspectRatio || "4:5"))],
    [
      sUi.rows.opticalLongEdge,
      escapeHtml(
        `${specimen.framing?.effectiveLongEdgePx || 0} px${specimen.framing?.belowResolutionFloor ? sUi.belowPrintFloor : ""}`
      ),
    ],
    [sUi.rows.sourceCaptures, escapeHtml(String(specimen.captureCount || 1))],
  ];

  const stylesheetLinks = (stylesheets || [])
    .map((href) => `<link rel="stylesheet" href="${escapeHtml(href)}">`)
    .join("\n    ");

  const rowsHtml = rows
    .map(
      ([label, valueHtml]) =>
        `<div class="flex items-baseline justify-between gap-4 py-2">\n` +
        `  <dt class="text-[var(--ink-muted)]">${escapeHtml(label)}</dt>\n` +
        `  <dd class="mono-meta text-right text-[var(--ink-primary)]">${valueHtml}</dd>\n` +
        `</div>`
    )
    .join("\n            ");

  const notesHtml = specimen.notes
    ? `<div class="rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3 text-xs text-[var(--ink-primary)]">\n` +
      `  <p class="mb-1 font-medium text-[var(--ink-muted)]">${escapeHtml(sUi.notes)}</p>\n` +
      `  <p>${escapeHtml(specimen.notes)}</p>\n` +
      `</div>`
    : "";

  const prevUrl = prev ? localizePath(`/specimen/${publicSpecimenKey(prev)}`, locale) : null;
  const nextUrl = next ? localizePath(`/specimen/${publicSpecimenKey(next)}`, locale) : null;

  const prevHtml = prevUrl
    ? `<a href="${escapeHtml(prevUrl)}" class="action">${escapeHtml(sUi.previous)}</a>`
    : "<span></span>";

  const nextHtml = nextUrl
    ? `<a href="${escapeHtml(nextUrl)}" class="action">${escapeHtml(sUi.next)}</a>`
    : "<span></span>";

  const exportedDay = String(bundle.exportedAt || "").slice(0, 10);
  const pageTitle = `${shortPlace} (${capturedDay}) | ${copy.siteName}`;
  const description = `${altText}.`;
  const enPath = `/specimen/${key}`;
  const nlPath = `/nl/specimen/${key}`;
  const canonicalUrl = `${origin}${locale === "nl" ? nlPath : enPath}`;
  const ogImageUrl = `${origin}${shareImage.path}`;
  const ogWidth = shareImage.width;
  const ogHeight = shareImage.height;
  const ogAlt = shareImage.alt || altText;
  const richJsonLd = JSON.stringify({
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "Photograph",
        name: pageTitle,
        description,
        url: canonicalUrl,
        image: `${origin}${img1600}`,
        dateCreated: specimen.capturedAt,
      },
      {
        "@type": "BreadcrumbList",
        itemListElement: [
          {
            "@type": "ListItem",
            position: 1,
            name: ui.nav.archive,
            item: `${origin}${localizePath("/", locale)}`,
          },
          {
            "@type": "ListItem",
            position: 2,
            name: shortPlace,
            item: canonicalUrl,
          },
        ],
      },
    ],
  }).replace(/</g, "\\u003c");
  const subtitleText = taxonomySubtitle ? `${capturedDay} · ${taxonomySubtitle}` : capturedDay;
  const navScript = `<script>(function(){var p=${JSON.stringify(prevUrl).replace(/</g, "\\u003c")},n=${JSON.stringify(nextUrl).replace(/</g, "\\u003c")};document.addEventListener("keydown",function(e){if(e.metaKey||e.ctrlKey||e.altKey||e.shiftKey)return;var t=e.target;if(t&&(t.tagName==="INPUT"||t.tagName==="TEXTAREA"||t.tagName==="SELECT"||t.isContentEditable))return;if(e.key==="ArrowLeft"&&p){location.href=p;}else if(e.key==="ArrowRight"&&n){location.href=n;}});})();</script>`;

  return `<!DOCTYPE html>
<html lang="${locale}">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <meta name="theme-color" media="(prefers-color-scheme: light)" content="#fafafa">
    <meta name="theme-color" media="(prefers-color-scheme: dark)" content="#0b0b0b">
    <title>${escapeHtml(pageTitle)}</title>
    <meta name="description" content="${escapeHtml(description)}">
    <meta property="og:type" content="article">
    <meta property="og:site_name" content="${escapeHtml(copy.siteName)}">
    <meta property="og:locale" content="${locale === "nl" ? "nl_NL" : "en_US"}">
    <meta property="og:title" content="${escapeHtml(pageTitle)}">
    <meta property="og:description" content="${escapeHtml(description)}">
    <meta property="og:url" content="${escapeHtml(canonicalUrl)}">
    <meta property="og:image" content="${escapeHtml(ogImageUrl)}">
    <meta property="og:image:width" content="${ogWidth}">
    <meta property="og:image:height" content="${ogHeight}">
    <meta property="og:image:alt" content="${escapeHtml(ogAlt)}">
    <meta name="twitter:card" content="summary_large_image">
    <meta name="twitter:title" content="${escapeHtml(pageTitle)}">
    <meta name="twitter:description" content="${escapeHtml(description)}">
    <meta name="twitter:image" content="${escapeHtml(ogImageUrl)}">
    <meta name="twitter:image:alt" content="${escapeHtml(ogAlt)}">
    <link rel="canonical" href="${escapeHtml(canonicalUrl)}">
    <link rel="alternate" hreflang="en" href="${escapeHtml(origin + enPath)}">
    <link rel="alternate" hreflang="nl" href="${escapeHtml(origin + nlPath)}">
    <link rel="alternate" hreflang="x-default" href="${escapeHtml(origin + enPath)}">
    <link rel="alternate" type="text/markdown" href="${escapeHtml(localizePath(`/specimen/${key}.md`, locale))}">
    <link rel="alternate" type="application/rss+xml" title="${escapeHtml(copy.siteName)}" href="/feed.xml">
    <link rel="icon" type="image/png" href="/icon.png">
    <link rel="apple-touch-icon" href="/apple-icon.png">
    <script type="application/ld+json">${richJsonLd}</script>
    <script defer data-domain="${escapeHtml(copy.plausibleDomain)}" data-api="/api/event" src="/api/script.js"></script>
    ${stylesheetLinks}
  </head>
  <body class="flex min-h-screen flex-col antialiased">
${renderSiteHeader({ locale, enPath, nlPath, plateCount: specimens.length })}
    <main class="page-column flex-1 px-5 py-8">
      <div class="space-y-8">
        <nav aria-label="${escapeHtml(sUi.breadcrumbAria)}" class="text-xs text-[var(--ink-muted)]">
          <a href="${escapeHtml(localizePath("/", locale))}" class="hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.archive)}</a>
          <span class="mx-2">/</span>
          <span class="text-[var(--ink-primary)]">${escapeHtml(shortPlace)}</span>
        </nav>
        <div class="grid gap-8 lg:grid-cols-[minmax(0,1fr)_360px]">
          <figure class="space-y-3">
            <div class="overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
              <img src="${escapeHtml(img1600)}" width="${specimen.images.width}" height="${specimen.images.height}" alt="${escapeHtml(altText)}" class="h-auto w-full object-contain">
            </div>
            <figcaption class="mono-meta flex flex-wrap items-center justify-between gap-2 text-xs text-[var(--ink-muted)]">
              <span>${specimen.images.width} x ${specimen.images.height} px</span>
              <a href="${escapeHtml(imgMaster)}" class="underline underline-offset-2 hover:text-[var(--ink-primary)]">${escapeHtml(sUi.fullPlateJpeg)}</a>
            </figcaption>
          </figure>
          <aside class="space-y-6">
            <div>
              <h1 class="text-xl font-semibold tracking-tight">${escapeHtml(shortPlace)}</h1>
              <p class="mt-1 text-sm text-[var(--ink-muted)]">${escapeHtml(subtitleText)}</p>
            </div>
            <dl class="divide-y divide-[var(--line-hairline)] border-y border-[var(--line-hairline)] text-xs">
              ${rowsHtml}
            </dl>
            ${notesHtml}
            <a href="${escapeHtml(contactHref(localizePath(`/specimen/${key}`, locale)))}" class="text-action inline-block">${escapeHtml(copy.reportMistake)}</a>
            <div class="flex items-center justify-between pt-2 text-xs">
              ${prevHtml}
              ${nextHtml}
            </div>
          </aside>
        </div>
      </div>
    </main>
${renderSiteFooter({ locale, exportedDay })}
    ${navScript}
  </body>
</html>
`;
}

// Issued grids (adr/0009): frozen, numbered sets of plates in R2 data/grids.json.
const GRIDS_KEY = "data/grids.json";
const GRID_SIZES = new Set([4, 9, 16]);
const GRID_ID_RE = /^[a-f0-9]{8}$/;
const TAXONOMY_ID_RE = /^[a-z0-9-]{1,32}$/;
const NON_STORE_ORIGINS = new Set(["other", "unbranded"]);

async function readGrids(env) {
  if (!env.MEDIA) return { grids: [], etag: null };
  const obj = await env.MEDIA.get(GRIDS_KEY);
  if (!obj) return { grids: [], etag: null };
  try {
    const parsed = JSON.parse(await obj.text());
    return { grids: Array.isArray(parsed?.grids) ? parsed.grids : [], etag: obj.etag };
  } catch {
    return { grids: [], etag: obj.etag };
  }
}

function amsterdamDay(date = new Date()) {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Amsterdam",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

function gridPlateKey(plateIds) {
  return [...plateIds].sort().join(",");
}

function randomGridId(taken) {
  for (;;) {
    const bytes = crypto.getRandomValues(new Uint8Array(4));
    const id = [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
    if (!taken.has(id)) return id;
  }
}

function parseGridRule(raw) {
  if (!raw || typeof raw !== "object") return null;
  const facing = raw.saddleFacing;
  if (facing !== "left" && facing !== "right") return null;
  const rule = { saddleFacing: facing };
  for (const key of ["bagOrigin", "bagColor", "bikeBrand"]) {
    const v = raw[key];
    if (v === undefined || v === null || v === "") continue;
    if (typeof v !== "string" || !TAXONOMY_ID_RE.test(v)) return null;
    rule[key] = v;
  }
  if (Boolean(rule.bagOrigin) === Boolean(rule.bagColor)) return null;
  return rule;
}

// Same family rule as web/lib/studio-grids.ts.
const GRID_EXCLUDE = new Set(printExclude);

function plateMatchesGridRule(specimen, rule) {
  if (GRID_EXCLUDE.has(specimen?.id)) return false;
  // The Mac marks a plate not grid-ready when its bag is off the saddle or its tags are unreviewed guesses (adr/0017).
  if (specimen?.ml?.gridReady === false) return false;
  const t = specimen?.taxonomy || {};
  if (t.saddleFacing !== rule.saddleFacing) return false;
  if (rule.bagOrigin) {
    if (t.bagOrigin !== rule.bagOrigin) return false;
  } else {
    if (t.bagOrigin && !NON_STORE_ORIGINS.has(t.bagOrigin)) return false;
    if (t.bagColor !== rule.bagColor) return false;
  }
  return (t.bikeBrand || null) === (rule.bikeBrand || null);
}

function decodeJpegDataUrl(value) {
  if (typeof value !== "string") return null;
  const match = value.match(/^data:image\/jpeg;base64,([A-Za-z0-9+/=]+)$/);
  if (!match) return null;
  let binary;
  try {
    binary = atob(match[1]);
  } catch {
    return null;
  }
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  if (bytes.length < 3 || bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) {
    return null;
  }
  return bytes;
}

function publicGrid(grid, origin) {
  return {
    id: grid.id,
    number: grid.number,
    size: grid.size,
    rule: grid.rule,
    plateIds: grid.plateIds,
    issuedAt: grid.issuedAt,
    print: grid.print === true,
    ...(grid.print === true
      ? { printedAt: grid.printedAt, priceEur: priceOf(grid), sold: grid.sold === true, code: grid.code ?? null }
      : {}),
    url: `${origin}/grid/${grid.id}`,
  };
}

// Short print code (adr/0015): 4 characters from an alphabet without 0, 1, i,
// l and o, given at release and printed as dry.amsterdam/p/<code>.
const PRINT_CODE_ALPHABET = "23456789abcdefghjkmnpqrstuvwxyz";
const PRINT_CODE_RE = /^[23456789abcdefghjkmnpqrstuvwxyz]{4}$/;

function randomPrintCode(grids) {
  const taken = new Set(grids.map((g) => g.code).filter(Boolean));
  for (;;) {
    const bytes = crypto.getRandomValues(new Uint8Array(4));
    const code = [...bytes].map((b) => PRINT_CODE_ALPHABET[b % PRINT_CODE_ALPHABET.length]).join("");
    if (!taken.has(code)) return code;
  }
}

// A released print keeps the price it was released at.
function priceOf(grid) {
  return grid.priceEur ?? printPrices[grid.size];
}

// Photo budget (docs/08-editions.md): a plate appears in at most one print of
// each size. Returns the print that already holds one of these plates.
function printConflict(grids, size, plateIds, selfId) {
  const wanted = new Set(plateIds);
  return (
    grids.find(
      (g) =>
        g.print === true &&
        g.id !== selfId &&
        Number(g.size) === size &&
        (g.plateIds || []).some((id) => wanted.has(id))
    ) || null
  );
}

function printConflictResponse(conflict) {
  const number = String(conflict.number).padStart(3, "0");
  return jsonResponse(
    { error: `A plate is already in print Grid No. ${number}. Each plate goes in one print per size.` },
    409
  );
}

async function writeGrids(env, grids, etag) {
  const body = JSON.stringify({ version: 1, grids }, null, 2);
  return env.MEDIA.put(GRIDS_KEY, body, {
    httpMetadata: { contentType: "application/json; charset=utf-8" },
    ...(etag ? { onlyIf: { etagMatches: etag } } : {}),
  });
}

async function handleGridIssue(request, env, origin) {
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed." }, 405);
  }
  if (!(await hasValidBookSession(request, env))) {
    return jsonResponse({ error: "Unauthorized." }, 401);
  }
  if (!env.MEDIA) {
    return jsonResponse({ error: "MEDIA R2 bucket binding is missing." }, 503);
  }
  let payload;
  try {
    payload = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON." }, 400);
  }

  const size = Number(payload?.size);
  const asPrint = payload?.print === true;
  const rule = parseGridRule(payload?.rule);
  const plateIds = Array.isArray(payload?.plateIds) ? payload.plateIds : null;
  if (!GRID_SIZES.has(size) || !rule || !plateIds) {
    return jsonResponse({ error: "Invalid size, rule or plates." }, 422);
  }
  if (
    plateIds.length !== size ||
    !plateIds.every((id) => typeof id === "string" && id.length <= 64) ||
    new Set(plateIds).size !== size
  ) {
    return jsonResponse({ error: "Plate list does not fill the grid." }, 422);
  }

  const { bundle } = await readLiveBundle(env);
  const byId = new Map((bundle.specimens || []).map((s) => [s.id, s]));
  for (const id of plateIds) {
    const specimen = byId.get(id);
    if (!specimen) return jsonResponse({ error: `Plate ${id} is not live.` }, 422);
    if (!plateMatchesGridRule(specimen, rule)) {
      return jsonResponse({ error: `Plate ${id} does not match the grid rule.` }, 422);
    }
  }

  const key = gridPlateKey(plateIds);
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const { grids, etag } = await readGrids(env);
    const existing = grids.find((g) => gridPlateKey(g.plateIds || []) === key);
    if (existing) {
      if (!asPrint || existing.print === true) {
        return jsonResponse({ ok: true, created: false, grid: publicGrid(existing, origin) });
      }
      // A grid issued by a postcard or post becomes a print.
      const conflict = printConflict(grids, size, existing.plateIds || [], existing.id);
      if (conflict) return printConflictResponse(conflict);
      const printed = { ...existing, print: true, printedAt: amsterdamDay(), priceEur: printPrices[size], code: randomPrintCode(grids) };
      const next = grids.map((g) => (g.id === existing.id ? printed : g));
      if (await writeGrids(env, next, etag)) {
        return jsonResponse({ ok: true, created: false, grid: publicGrid(printed, origin) });
      }
      continue;
    }
    if (asPrint) {
      const conflict = printConflict(grids, size, plateIds, null);
      if (conflict) return printConflictResponse(conflict);
    }

    const shareBytes = decodeJpegDataUrl(payload?.shareImage);
    if (!shareBytes || shareBytes.length > SHARE_IMAGE_MAX_BYTES) {
      return jsonResponse({ error: "Share image must be a JPEG under 300 KB." }, 422);
    }

    const id = randomGridId(new Set(grids.map((g) => g.id)));
    const number = grids.reduce((max, g) => Math.max(max, Number(g.number) || 0), 0) + 1;
    const shareKey = `grids/${id}/share.jpg`;
    const grid = {
      id,
      number,
      size,
      rule,
      plateIds,
      issuedAt: amsterdamDay(),
      shareImage: shareKey,
      ...(asPrint
        ? { print: true, printedAt: amsterdamDay(), priceEur: printPrices[size], code: randomPrintCode(grids) }
        : {}),
    };

    await env.MEDIA.put(shareKey, shareBytes, {
      httpMetadata: { contentType: "image/jpeg" },
    });
    if (await writeGrids(env, [...grids, grid], etag)) {
      return jsonResponse({ ok: true, created: true, grid: publicGrid(grid, origin) });
    }
    await env.MEDIA.delete(shareKey);
  }
  return jsonResponse({ error: "Grid store changed during issue. Try again." }, 409);
}

// Lab files: full-size print files in R2, shared with the lab by a capability
// URL (dry.amsterdam/f/<token>/<file>). Studio uploads them in parts because a
// 4×4 print file is larger than one Worker request may carry.
const LAB_FILES_KEY = "private/print-files.json";
const LAB_TOKEN_RE = /^[a-f0-9]{32}$/;
const LAB_FILENAME_RE = /^[a-z0-9][a-z0-9-]{0,80}\.(png|jpg)$/;
const LAB_PART_MAX_BYTES = 50 * 1024 * 1024;
const LAB_FILE_MAX_BYTES = 300 * 1024 * 1024;

function labKey(token, filename) {
  return `private/print-files/${token}/${filename}`;
}

async function readLabFiles(env) {
  const obj = await env.MEDIA.get(LAB_FILES_KEY);
  if (!obj) return { files: [], etag: null };
  try {
    const parsed = JSON.parse(await obj.text());
    return { files: Array.isArray(parsed?.files) ? parsed.files : [], etag: obj.etag };
  } catch {
    return { files: [], etag: obj.etag };
  }
}

function labFileUrl(origin, file) {
  return `${origin}/f/${file.token}/${file.filename}`;
}

async function handleLabFiles(request, env, origin, cleaned) {
  if (!(await hasValidBookSession(request, env))) {
    return jsonResponse({ error: "Unauthorized." }, 401);
  }
  if (!env.MEDIA) {
    return jsonResponse({ error: "MEDIA R2 bucket binding is missing." }, 503);
  }
  const url = new URL(request.url);

  if (cleaned === "/api/print-files" && request.method === "GET") {
    const { files } = await readLabFiles(env);
    return jsonResponse({
      files: files.map((f) => ({ ...f, url: labFileUrl(origin, f) })),
    });
  }

  if (cleaned === "/api/print-files/start" && request.method === "POST") {
    const payload = await request.json().catch(() => null);
    const filename = typeof payload?.filename === "string" ? payload.filename.toLowerCase() : "";
    if (!LAB_FILENAME_RE.test(filename)) {
      return jsonResponse({ error: "Invalid filename." }, 422);
    }
    const bytes = crypto.getRandomValues(new Uint8Array(16));
    const token = [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
    const contentType = filename.endsWith(".jpg") ? "image/jpeg" : "image/png";
    const upload = await env.MEDIA.createMultipartUpload(labKey(token, filename), {
      httpMetadata: { contentType },
    });
    return jsonResponse({ token, filename, uploadId: upload.uploadId });
  }

  if (cleaned === "/api/print-files/part" && request.method === "PUT") {
    const token = url.searchParams.get("token") || "";
    const filename = url.searchParams.get("filename") || "";
    const uploadId = url.searchParams.get("uploadId") || "";
    const partNumber = Number(url.searchParams.get("part"));
    if (
      !LAB_TOKEN_RE.test(token) ||
      !LAB_FILENAME_RE.test(filename) ||
      !uploadId ||
      !Number.isInteger(partNumber) ||
      partNumber < 1 ||
      partNumber > 100
    ) {
      return jsonResponse({ error: "Invalid part." }, 422);
    }
    const length = Number(request.headers.get("Content-Length") || "0");
    if (!length || length > LAB_PART_MAX_BYTES) {
      return jsonResponse({ error: "Part size out of range." }, 413);
    }
    const upload = env.MEDIA.resumeMultipartUpload(labKey(token, filename), uploadId);
    const part = await upload.uploadPart(partNumber, request.body);
    return jsonResponse({ partNumber: part.partNumber, etag: part.etag });
  }

  if (cleaned === "/api/print-files/complete" && request.method === "POST") {
    const payload = await request.json().catch(() => null);
    const token = typeof payload?.token === "string" ? payload.token : "";
    const filename = typeof payload?.filename === "string" ? payload.filename : "";
    const uploadId = typeof payload?.uploadId === "string" ? payload.uploadId : "";
    const parts = Array.isArray(payload?.parts) ? payload.parts : null;
    const kind = payload?.kind === "print" ? "print" : "test";
    const gridId = typeof payload?.gridId === "string" && GRID_ID_RE.test(payload.gridId) ? payload.gridId : null;
    if (
      !LAB_TOKEN_RE.test(token) ||
      !LAB_FILENAME_RE.test(filename) ||
      !uploadId ||
      !parts ||
      parts.length === 0 ||
      !parts.every((p) => Number.isInteger(p?.partNumber) && typeof p?.etag === "string")
    ) {
      return jsonResponse({ error: "Invalid upload." }, 422);
    }
    const upload = env.MEDIA.resumeMultipartUpload(labKey(token, filename), uploadId);
    const object = await upload.complete(
      parts.map((p) => ({ partNumber: p.partNumber, etag: p.etag }))
    );
    if (object.size > LAB_FILE_MAX_BYTES) {
      await env.MEDIA.delete(labKey(token, filename));
      return jsonResponse({ error: "File too large." }, 413);
    }
    const file = {
      token,
      filename,
      kind,
      gridId,
      bytes: object.size,
      createdAt: new Date().toISOString(),
    };
    for (let attempt = 0; attempt < 3; attempt += 1) {
      const { files, etag } = await readLabFiles(env);
      const stored = await env.MEDIA.put(
        LAB_FILES_KEY,
        JSON.stringify({ version: 1, files: [...files, file] }, null, 2),
        {
          httpMetadata: { contentType: "application/json; charset=utf-8" },
          ...(etag ? { onlyIf: { etagMatches: etag } } : {}),
        }
      );
      if (stored) return jsonResponse({ ok: true, file: { ...file, url: labFileUrl(origin, file) } });
    }
    return jsonResponse({ error: "File list changed during upload. Try again." }, 409);
  }

  return jsonResponse({ error: "Not found." }, 404);
}

// Public capability URL for one lab file. Anyone with the link can download it.
async function handleLabFileDownload(request, env, token, filename) {
  if (!env.MEDIA || !LAB_TOKEN_RE.test(token) || !LAB_FILENAME_RE.test(filename)) {
    return jsonResponse({ error: "Not found." }, 404);
  }
  const object = await env.MEDIA.get(labKey(token, filename));
  if (!object) return jsonResponse({ error: "Not found." }, 404);
  const headers = new Headers();
  object.writeHttpMetadata(headers);
  headers.set("Content-Length", String(object.size));
  headers.set("Content-Disposition", `attachment; filename="${filename}"`);
  headers.set("X-Robots-Tag", "noindex, nofollow");
  return withSecurityHeaders(
    new Response(request.method === "HEAD" ? null : object.body, { status: 200, headers }),
    { cacheControl: "private, no-store" }
  );
}

// Studio marks a released print sold, or available again.
async function handleGridSold(request, env, origin) {
  if (request.method !== "POST") return jsonResponse({ error: "Method not allowed." }, 405);
  if (!(await hasValidBookSession(request, env))) return jsonResponse({ error: "Unauthorized." }, 401);
  if (!env.MEDIA) return jsonResponse({ error: "MEDIA R2 bucket binding is missing." }, 503);
  const payload = await request.json().catch(() => null);
  if (!payload || typeof payload.id !== "string" || typeof payload.sold !== "boolean") {
    return jsonResponse({ error: "Invalid id or sold flag." }, 422);
  }
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const { grids, etag } = await readGrids(env);
    const grid = grids.find((g) => g.id === payload.id && g.print === true);
    if (!grid) return jsonResponse({ error: "No released print has this id." }, 404);
    const updated = { ...grid, sold: payload.sold };
    if (await writeGrids(env, grids.map((g) => (g.id === grid.id ? updated : g)), etag)) {
      return jsonResponse({ ok: true, grid: publicGrid(updated, origin) });
    }
  }
  return jsonResponse({ error: "Grid store changed. Try again." }, 409);
}

// Emails left on a print page. Private: Studio only.
async function handleGridAsks(request, env) {
  if (request.method !== "GET") return jsonResponse({ error: "Method not allowed." }, 405);
  if (!(await hasValidBookSession(request, env))) return jsonResponse({ error: "Unauthorized." }, 401);
  const asks = (await readWaitlist(env))
    .filter((entry) => Number.isInteger(entry?.grid))
    .map(({ grid, email, createdAt }) => ({ grid, email, createdAt }));
  return jsonResponse({ asks });
}

async function readWaitlist(env) {
  const stored = await env.MEDIA?.get("private/waitlist.json");
  if (!stored) return [];
  try {
    const parsed = JSON.parse(await stored.text());
    return Array.isArray(parsed?.entries) ? parsed.entries : [];
  } catch {
    return [];
  }
}

const ASK_MAIL_FROM = "asks@notify.dry.amsterdam";
// The ask form is open to anyone, so the mail it causes has a ceiling. Studio still lists every ask.
const ASK_MAILS_PER_DAY = 20;

/** Mails a new ask to the owner. The recipient is a secret. A failed mail never loses the ask. */
async function mailAsk(env, { grid, email, entries }) {
  const to = typeof env.DRY_NOTIFY_TO === "string" ? env.DRY_NOTIFY_TO.trim() : "";
  if (!env.EMAIL || !to) {
    console.error("ask mail skipped: EMAIL binding or DRY_NOTIFY_TO is missing");
    return;
  }
  const dayAgo = Date.now() - 24 * 60 * 60 * 1000;
  const today = entries.filter((e) => Number.isInteger(e?.grid) && Date.parse(e.createdAt) > dayAgo);
  if (today.length > ASK_MAILS_PER_DAY) return;

  const size = printSizes[String(grid.size)];
  const number = `#${String(grid.number).padStart(3, "0")}`;
  const sold = grid.sold === true ? ", already sold" : "";
  const what = `${number}, ${size.wCm}×${size.hCm} cm, €${priceOf(grid)}${sold}`;
  const origin = "https://dry.amsterdam";
  try {
    await env.EMAIL.send({
      to,
      from: { email: ASK_MAIL_FROM, name: siteCopy.siteName },
      replyTo: email,
      subject: `Ask about print ${what}`,
      text: [
        `${email} asked about print ${what}.`,
        "Reply to this email to answer them.",
        `Print: ${origin}/grid/${grid.id}\nStudio: ${origin}/studio/prints`,
      ].join("\n\n"),
    });
  } catch (error) {
    console.error("ask mail failed", error?.code || error?.message);
  }
}

/** The email form on print pages. A plain HTML post, so it works without script. */
function renderAskForm({ locale, gridNumber = null, asked = null }) {
  const p = getUiCopy(locale).prints;
  if (asked === "1") {
    return `<p role="status" class="mono-meta text-xs text-[var(--ink-primary)]">${escapeHtml(p.asked)}</p>`;
  }
  const error = asked === "0" ? `<p role="alert" class="mono-meta text-xs text-[var(--ink-muted)]">${escapeHtml(p.askError)}</p>` : "";
  return `<form method="post" action="/api/waitlist" class="space-y-3">
              <input type="hidden" name="slot" value="print-page">
              <input type="hidden" name="locale" value="${locale}">
              <input type="hidden" name="grid" value="${gridNumber}">
              <input type="text" name="company" tabindex="-1" autocomplete="off" aria-hidden="true" class="hidden">
              <div class="index-field">
                <label for="ask-email" class="index-label">${escapeHtml(p.emailLabel)}</label>
                <input id="ask-email" name="email" type="email" autocomplete="email" required class="index-input">
              </div>
              <button type="submit" class="action">${escapeHtml(p.askButton)}</button>
              ${error}
            </form>`;
}

/** Sale state of a released print: price, the photos it uses up, the ask form. */
function renderPrintSale({ bundle, grid, locale, asked }) {
  const p = getUiCopy(locale).prints;
  const side = Math.round(Math.sqrt(grid.size));
  const used = new Set(grid.plateIds || []);
  const cells = [...(bundle.specimens || [])]
    .sort((a, b) => String(a.capturedAt).localeCompare(String(b.capturedAt)))
    .map((s) => `<i class="block h-2.5 w-1.5 ${used.has(s.id) ? "bg-[var(--ink-primary)]" : "bg-[var(--line-hairline)]"}"></i>`)
    .join("");
  const status = grid.sold ? p.sold : p.available;
  const { wCm, hCm } = printSizes[grid.size];
  return `<div class="space-y-4">
              <p class="mono-meta text-sm text-[var(--ink-primary)]">${escapeHtml(`${wCm}×${hCm} cm · €${priceOf(grid)} · 1/1 · ${status}`)}</p>
              <p class="text-sm text-[var(--ink-muted)]">${escapeHtml(p.terms)}</p>
              <p class="text-sm leading-relaxed text-[var(--ink-muted)]">${escapeHtml(p.usedUp(grid.size, `${side}×${side}`))}</p>
              <div aria-hidden="true" class="flex flex-wrap gap-0.5">${cells}</div>
              <p class="meta-label">${escapeHtml(p.mapCaption((bundle.specimens || []).length))}</p>
              ${grid.sold ? "" : renderAskForm({ locale, gridNumber: grid.number, asked })}
              <a href="${escapeHtml(localizePath("/prints", locale))}" class="text-action inline-block">${escapeHtml(p.allPrints)}</a>
            </div>`;
}

function formatGridRule(rule, taxonomy, locale) {
  const g = getUiCopy(locale).grid;
  const parts = [];
  if (rule.bagOrigin) parts.push(labelFor(rule.bagOrigin, taxonomy.bagOrigin, locale));
  if (rule.bagColor) parts.push(labelFor(rule.bagColor, taxonomy.bagColor, locale));
  if (rule.bikeBrand) parts.push(labelFor(rule.bikeBrand, taxonomy.bikeBrand, locale));
  parts.push(rule.saddleFacing === "left" ? g.facingLeft : g.facingRight);
  return parts.join(" · ");
}

function renderGridHtml({ bundle, grid, plates, taxonomy, stylesheets, origin, locale, asked }) {
  const copy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const g = ui.grid;
  const side = Math.round(Math.sqrt(grid.size));
  const sizeLabel = `${side}×${side}`;
  const title = g.title(grid.number);
  const ruleText = formatGridRule(grid.rule, taxonomy, locale);

  const days = plates.map((p) => String(p.capturedAt || "").slice(0, 7)).filter(Boolean).sort();
  const capturedSpan =
    days.length === 0 ? null : days[0] === days[days.length - 1] ? days[0] : g.span(days[0], days[days.length - 1]);
  const hoodCounts = new Map();
  for (const p of plates) {
    const hood = formatNeighborhood(p, locale);
    hoodCounts.set(hood, (hoodCounts.get(hood) || 0) + 1);
  }
  const districts = [...hoodCounts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 3)
    .map(([h]) => h)
    .join(", ");

  const enPath = `/grid/${grid.id}`;
  const nlPath = `/nl/grid/${grid.id}`;
  const canonicalUrl = `${origin}${locale === "nl" ? nlPath : enPath}`;
  const pageTitle = `${title} | ${copy.siteName}`;
  const description = `${sizeLabel} · ${ruleText}. ${g.plateCount(plates.length)}.`;
  const ogImageUrl = `${origin}/media/${grid.shareImage}`;
  const exportedDay = String(bundle.exportedAt || "").slice(0, 10);

  const stylesheetLinks = (stylesheets || [])
    .map((href) => `<link rel="stylesheet" href="${escapeHtml(href)}">`)
    .join("\n    ");

  const rows = [
    [g.rows.size, sizeLabel],
    [g.rows.rule, ruleText],
    [g.rows.issued, grid.issuedAt],
    ...(capturedSpan ? [[g.rows.captured, capturedSpan]] : []),
    ...(districts ? [[g.rows.neighborhoods, districts]] : []),
  ]
    .map(
      ([label, value]) =>
        `<div class="flex items-baseline justify-between gap-4 py-2">\n` +
        `  <dt class="text-[var(--ink-muted)]">${escapeHtml(label)}</dt>\n` +
        `  <dd class="mono-meta text-right text-[var(--ink-primary)]">${escapeHtml(value)}</dd>\n` +
        `</div>`
    )
    .join("\n            ");

  const gapClass = side === 2 ? "gap-2" : side === 3 ? "gap-1.5" : "gap-1";
  const tiles = plates
    .map((p) => {
      const href = localizePath(`/specimen/${publicSpecimenKey(p)}`, locale);
      const src = `/media/${String(p.images.w800).replace(/^\/+/, "")}`;
      const alt = formatSpecimenAlt(p, taxonomy, locale);
      return `<a href="${escapeHtml(href)}" class="block aspect-[4/5] overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]"><img src="${escapeHtml(src)}" alt="${escapeHtml(alt)}" loading="lazy" class="h-full w-full object-cover"></a>`;
    })
    .join("\n              ");

  return `<!DOCTYPE html>
<html lang="${locale}">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <meta name="theme-color" media="(prefers-color-scheme: light)" content="#fafafa">
    <meta name="theme-color" media="(prefers-color-scheme: dark)" content="#0b0b0b">
    <title>${escapeHtml(pageTitle)}</title>
    <meta name="description" content="${escapeHtml(description)}">
    <meta property="og:type" content="article">
    <meta property="og:site_name" content="${escapeHtml(copy.siteName)}">
    <meta property="og:locale" content="${locale === "nl" ? "nl_NL" : "en_US"}">
    <meta property="og:title" content="${escapeHtml(pageTitle)}">
    <meta property="og:description" content="${escapeHtml(description)}">
    <meta property="og:url" content="${escapeHtml(canonicalUrl)}">
    <meta property="og:image" content="${escapeHtml(ogImageUrl)}">
    <meta property="og:image:width" content="800">
    <meta property="og:image:height" content="1000">
    <meta property="og:image:alt" content="${escapeHtml(description)}">
    <meta name="twitter:card" content="summary_large_image">
    <meta name="twitter:title" content="${escapeHtml(pageTitle)}">
    <meta name="twitter:description" content="${escapeHtml(description)}">
    <meta name="twitter:image" content="${escapeHtml(ogImageUrl)}">
    <link rel="canonical" href="${escapeHtml(canonicalUrl)}">
    <link rel="alternate" hreflang="en" href="${escapeHtml(origin + enPath)}">
    <link rel="alternate" hreflang="nl" href="${escapeHtml(origin + nlPath)}">
    <link rel="alternate" hreflang="x-default" href="${escapeHtml(origin + enPath)}">
    <link rel="icon" type="image/png" href="/icon.png">
    <link rel="apple-touch-icon" href="/apple-icon.png">
    <script defer data-domain="${escapeHtml(copy.plausibleDomain)}" data-api="/api/event" src="/api/script.js"></script>
    ${stylesheetLinks}
  </head>
  <body class="flex min-h-screen flex-col antialiased">
${renderSiteHeader({ locale, enPath, nlPath, plateCount: (bundle.specimens || []).length })}
    <main class="page-column flex-1 px-5 py-8">
      <div class="space-y-8">
        <nav aria-label="${escapeHtml(ui.specimen.breadcrumbAria)}" class="text-xs text-[var(--ink-muted)]">
          <a href="${escapeHtml(localizePath("/", locale))}" class="hover:text-[var(--ink-primary)]">${escapeHtml(ui.nav.archive)}</a>
          <span class="mx-2">/</span>
          <span class="text-[var(--ink-primary)]">${escapeHtml(title)}</span>
        </nav>
        <div class="grid gap-8 lg:grid-cols-[minmax(0,1fr)_360px]">
          <div class="border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2 sm:p-3">
            <div class="grid grid-cols-${side} ${gapClass}">
              ${tiles}
            </div>
          </div>
          <aside class="space-y-6">
            <div>
              <h1 class="text-xl font-semibold tracking-tight">${escapeHtml(title)}</h1>
              <p class="mt-1 text-sm text-[var(--ink-muted)]">${escapeHtml(`${sizeLabel} · ${ruleText}`)}</p>
            </div>
            <dl class="divide-y divide-[var(--line-hairline)] border-y border-[var(--line-hairline)] text-xs">
              ${rows}
            </dl>
            ${grid.print === true ? renderPrintSale({ bundle, grid, locale, asked }) : ""}
          </aside>
        </div>
      </div>
    </main>
${renderSiteFooter({ locale, exportedDay })}
  </body>
</html>
`;
}

async function handleNotFound(request, env, origin, { robotsTag = null, includeVaryAccept = false } = {}) {
  if (env.ASSETS) {
    try {
      const notFoundUrl = new URL("/404.html", origin);
      const res = await env.ASSETS.fetch(new Request(notFoundUrl.toString()));
      if (res.ok) {
        return withSecurityHeaders(
          new Response(request.method === "HEAD" ? null : res.body, {
            status: 404,
            headers: {
              "Content-Type": "text/html; charset=utf-8",
              "Cache-Control": "no-store",
            },
          }),
          { includeVaryAccept, robotsTag }
        );
      }
    } catch {
      // Fallback below
    }
  }
  return textResponse(request.method === "HEAD" ? null : "Not found", "text/plain; charset=utf-8", 404, {
    includeVaryAccept,
    cacheControl: "no-store",
    robotsTag,
  });
}

async function handlePublishApi(request, env, pathname) {
  const authError = await verifyPublishAuth(request, env);
  if (authError) return authError;

  if (!env.MEDIA) {
    return jsonResponse({ error: "MEDIA R2 bucket binding is missing." }, 503);
  }

  if (pathname === "/api/publish/status") {
    if (request.method !== "GET") {
      return jsonResponse({ error: "Method not allowed." }, 405);
    }
    const { exists, bundle } = await readLiveBundle(env);
    return jsonResponse({
      ok: true,
      count: (bundle.specimens || []).length,
      exportedAt: exists ? bundle.exportedAt : null,
      slugs: (bundle.specimens || []).map((s) => s.slug),
    });
  }

  if (pathname === "/api/publish/waitlist") {
    if (request.method !== "GET") {
      return jsonResponse({ error: "Method not allowed." }, 405);
    }
    const obj = await env.MEDIA.get("private/waitlist.json");
    if (!obj) {
      return jsonResponse({ count: 0, entries: [] });
    }
    const text = await obj.text();
    return textResponse(text, "application/json; charset=utf-8", 200, {
      cacheControl: "no-store",
    });
  }

  if (pathname === "/api/publish/manifest") {
    if (request.method !== "PUT") {
      return jsonResponse({ error: "Method not allowed." }, 405);
    }
    const contentLengthHeader = Number(request.headers.get("Content-Length") || "0");
    if (contentLengthHeader > MAX_MANIFEST_BYTES) {
      return jsonResponse({ error: "Manifest exceeds 5 MB limit." }, 413);
    }

    const buffer = await request.arrayBuffer();
    if (buffer.byteLength > MAX_MANIFEST_BYTES) {
      return jsonResponse({ error: "Manifest exceeds 5 MB limit." }, 413);
    }

    let parsed;
    try {
      parsed = JSON.parse(new TextDecoder().decode(buffer));
    } catch {
      return jsonResponse({ error: "Invalid JSON payload." }, 400);
    }

    const validationError = validateManifest(parsed);
    if (validationError) {
      return jsonResponse({ error: validationError }, 400);
    }
    // Public coordinates are never exact (adr/0004). Refuse a leak even if a client asks for one.
    if (parsed.gpsPolicy === "exact") {
      return jsonResponse({ error: "gpsPolicy exact is not allowed on the public archive." }, 422);
    }

    const encoded = JSON.stringify(parsed, null, 2);
    await env.MEDIA.put("data/specimens.json", encoded, {
      httpMetadata: { contentType: "application/json; charset=utf-8" },
    });

    return jsonResponse({
      ok: true,
      count: parsed.specimens.length,
      exportedAt: parsed.exportedAt,
    });
  }

  const mediaPutMatch = pathname.match(
    /^\/api\/publish\/media\/([a-z0-9-]{1,64})\/(master\.jpg|1600\.jpg|800\.jpg)$/
  );
  if (mediaPutMatch) {
    if (request.method !== "PUT") {
      return jsonResponse({ error: "Method not allowed." }, 405);
    }

    const [, slug, variant] = mediaPutMatch;
    const contentType = (request.headers.get("Content-Type") || "").toLowerCase();
    if (!contentType.startsWith("image/jpeg")) {
      return jsonResponse({ error: "Content-Type must be image/jpeg." }, 415);
    }

    const maxBytes = variant === "master.jpg" ? MAX_MASTER_IMAGE_BYTES : MAX_VARIANT_IMAGE_BYTES;
    const contentLengthHeader = Number(request.headers.get("Content-Length") || "0");
    if (contentLengthHeader > maxBytes) {
      return jsonResponse({ error: "Image payload exceeds size limit." }, 413);
    }

    const buffer = await request.arrayBuffer();
    if (buffer.byteLength > maxBytes) {
      return jsonResponse({ error: "Image payload exceeds size limit." }, 413);
    }
    const bytes = new Uint8Array(buffer);
    if (bytes.byteLength < 4 || bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) {
      return jsonResponse({ error: "Payload is not a valid JPEG." }, 400);
    }

    const key = `images/${slug}/${variant}`;
    const stored = await env.MEDIA.put(key, buffer, {
      httpMetadata: { contentType: "image/jpeg" },
    });

    return jsonResponse({
      ok: true,
      key,
      bytes: buffer.byteLength,
      etag: stored ? stored.httpEtag : null,
    });
  }

  const mediaDeleteMatch = pathname.match(/^\/api\/publish\/media\/([a-z0-9-]{1,64})$/);
  if (mediaDeleteMatch) {
    if (request.method !== "DELETE") {
      return jsonResponse({ error: "Method not allowed." }, 405);
    }
    const slug = mediaDeleteMatch[1];
    await env.MEDIA.delete([
      `images/${slug}/master.jpg`,
      `images/${slug}/1600.jpg`,
      `images/${slug}/800.jpg`,
    ]);
    return jsonResponse({ ok: true, deleted: slug });
  }

  return jsonResponse({ error: "Unknown publish endpoint." }, 404);
}

// Waitlist source (docs/08-editions.md): QR codes, posts and listings carry
// ?src=<tag>. The first tag a visitor arrives with is kept for 180 days and
// stored with their waitlist signup.
const SOURCE_COOKIE = "dry_src";
const SOURCE_RE = /^[a-z0-9][a-z0-9-]{0,39}$/;

function cleanSource(value) {
  const v = typeof value === "string" ? value.trim().toLowerCase() : "";
  return SOURCE_RE.test(v) ? v : null;
}

function withSourceCookie(request, response) {
  if (request.method !== "GET") return response;
  const tag = cleanSource(new URL(request.url).searchParams.get("src"));
  if (!tag || readCookie(request, SOURCE_COOKIE)) return response;
  const res = new Response(response.body, response);
  res.headers.append(
    "Set-Cookie",
    `${SOURCE_COOKIE}=${tag}; Path=/; Secure; SameSite=Lax; Max-Age=15552000`
  );
  return res;
}

export default {
  async fetch(request, env, ctx) {
    return withSourceCookie(request, await handleRequest(request, env, ctx));
  },
};

async function handleRequest(request, env, ctx) {
  {
    const url = new URL(request.url);
    const pathname = url.pathname;
    const cleaned = pathname === "/" ? "/" : pathname.replace(/\/+$/, "");
    const isReadMethod = request.method === "GET" || request.method === "HEAD";

    // Canonical domain redirect: www.dry.amsterdam and legacy dry.michellzappa.com -> https://dry.amsterdam
    // Keep /api/publish/* accessible on legacy host so older Mac app builds never fail on a 301.
    const host = url.hostname.toLowerCase();
    if (
      host === "www.dry.amsterdam" ||
      (host === "dry.michellzappa.com" && !cleaned.startsWith("/api/publish/"))
    ) {
      const target = `https://dry.amsterdam${pathname}${url.search}`;
      return withSecurityHeaders(
        new Response(null, { status: 301, headers: { Location: target } }),
        { cacheControl: "public, max-age=3600" }
      );
    }

    // Block internal build metadata from public requests.
    if (cleaned === "/_shell-assets.json" || cleaned === "/_taxonomy.json") {
      return handleNotFound(request, env, url.origin, { cacheControl: "no-store" });
    }

    // First-party Plausible analytics proxy (script + event beacon).
    if (cleaned === "/api/script.js") {
      return handlePlausibleScript(request);
    }
    if (cleaned === "/api/event") {
      return handlePlausibleEvent(request, ctx);
    }

    // Print edition waitlist capture (Cloudflare R2 private/waitlist.json).
    if (cleaned === "/api/waitlist") {
      if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      if (!env.MEDIA) {
        return jsonResponse({ error: "Storage unavailable." }, 503);
      }
      const isForm = (request.headers.get("Content-Type") || "")
        .toLowerCase()
        .startsWith("application/x-www-form-urlencoded");
      let payload;
      try {
        const raw = await request.text();
        if (raw.length > 2048) {
          return jsonResponse({ error: "Payload too large." }, 413);
        }
        payload = isForm ? Object.fromEntries(new URLSearchParams(raw)) : JSON.parse(raw);
      } catch {
        return jsonResponse({ error: "Invalid JSON." }, 400);
      }

      // A print page posts a form and gets sent back to itself.
      const gridNumber = Number(payload?.grid);
      const askedGrid = Number.isInteger(gridNumber) && gridNumber > 0
        ? (await readGrids(env)).grids.find((g) => g.number === gridNumber && g.print === true)
        : null;
      const done = (ok, status = 200, error = null) => {
        if (!isForm) return jsonResponse(ok ? { ok: true } : { error }, status);
        const path = askedGrid ? `/grid/${askedGrid.id}` : "/prints";
        const target = localizePath(path, payload?.locale === "nl" ? "nl" : "en");
        return withSecurityHeaders(
          new Response(null, { status: 303, headers: { Location: `${target}?asked=${ok ? 1 : 0}` } }),
          { cacheControl: "no-store" }
        );
      };

      // Honeypot: silently accept bot submissions without recording.
      const honeypot = typeof payload?.company === "string" ? payload.company.trim() : "";
      if (honeypot.length > 0) {
        return done(true);
      }

      const rawEmail = typeof payload?.email === "string" ? payload.email.trim().toLowerCase() : "";
      if (
        rawEmail.length < 5 ||
        rawEmail.length > 254 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(rawEmail)
      ) {
        return done(false, 400, "Invalid email");
      }

      const entries = await readWaitlist(env);
      const asked = askedGrid?.number;
      const known = entries.some(
        (entry) => entry && entry.email === rawEmail && (asked === undefined || entry.grid === asked)
      );
      if (!known) {
        const slot = typeof payload?.slot === "string" && SOURCE_RE.test(payload.slot) ? payload.slot : null;
        entries.push({
          email: rawEmail,
          createdAt: new Date().toISOString(),
          src: cleanSource(payload?.src) || cleanSource(readCookie(request, SOURCE_COOKIE)) || "direct",
          ...(slot ? { slot } : {}),
          ...(asked !== undefined ? { grid: asked } : {}),
        });
        await env.MEDIA.put(
          "private/waitlist.json",
          JSON.stringify({ count: entries.length, entries }, null, 2),
          {
            httpMetadata: { contentType: "application/json; charset=utf-8" },
          }
        );
        if (askedGrid) ctx.waitUntil(mailAsk(env, { grid: askedGrid, email: rawEmail, entries }));
      }

      return done(true);
    }

    // Book editor authentication & private R2 cloud sync.
    if (cleaned === "/api/book-auth") {
      if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      const configured = typeof env.DRY_PUBLISH_TOKEN === "string" ? env.DRY_PUBLISH_TOKEN.trim() : "";
      if (configured.length < 16) {
        return jsonResponse({ error: "Book auth is not configured." }, 503);
      }
      const contentType = (request.headers.get("Content-Type") || "").toLowerCase();
      let provided = "";
      let isJson = false;
      if (contentType.includes("application/json")) {
        isJson = true;
        try {
          const body = await request.json();
          provided = typeof body?.token === "string" ? body.token.trim() : "";
        } catch {
          provided = "";
        }
      } else {
        try {
          const form = await request.formData();
          const val = form.get("token");
          provided = typeof val === "string" ? val.trim() : "";
        } catch {
          provided = "";
        }
      }

      if (!provided || !(await timingSafeStringEqual(provided, configured))) {
        if (isJson) {
          return jsonResponse({ error: "Invalid token." }, 401);
        }
        return withSecurityHeaders(
          new Response(null, { status: 303, headers: { Location: "/book?err=1" } }),
          { cacheControl: "no-store", robotsTag: "noindex, nofollow" }
        );
      }

      const sessionHex = await sha256Hex(`dry-book-session-v1:${configured}`);
      const cookieHeader = `${BOOK_SESSION_COOKIE}=${sessionHex}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=2592000`;
      if (isJson) {
        return withSecurityHeaders(
          new Response(JSON.stringify({ ok: true }), {
            status: 200,
            headers: {
              "Content-Type": "application/json; charset=utf-8",
              "Set-Cookie": cookieHeader,
            },
          }),
          { cacheControl: "no-store" }
        );
      }
      return withSecurityHeaders(
        new Response(null, {
          status: 303,
          headers: {
            Location: "/book",
            "Set-Cookie": cookieHeader,
          },
        }),
        { cacheControl: "no-store", robotsTag: "noindex, nofollow" }
      );
    }

    if (cleaned === "/api/book-logout") {
      if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      const clearCookie = `${BOOK_SESSION_COOKIE}=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0`;
      return withSecurityHeaders(
        new Response(null, {
          status: 303,
          headers: {
            Location: "/book",
            "Set-Cookie": clearCookie,
          },
        }),
        { cacheControl: "no-store", robotsTag: "noindex, nofollow" }
      );
    }

    if (cleaned === "/api/book-plan") {
      if (!(await hasValidBookSession(request, env))) {
        return jsonResponse({ error: "Unauthorized." }, 401);
      }
      if (!env.MEDIA) {
        return jsonResponse({ error: "Storage unavailable." }, 503);
      }
      if (request.method === "GET") {
        const obj = await env.MEDIA.get("private/book-plan.json");
        if (!obj) {
          return jsonResponse({ exists: false, plan: null }, 200);
        }
        const raw = await obj.text();
        return textResponse(raw, "application/json; charset=utf-8", 200, {
          cacheControl: "no-store",
        });
      }
      if (request.method === "PUT") {
        const raw = await request.text();
        if (raw.length > MAX_BOOK_PLAN_BYTES) {
          return jsonResponse({ error: "Book plan too large." }, 413);
        }
        let parsed;
        try {
          parsed = JSON.parse(raw);
        } catch {
          return jsonResponse({ error: "Invalid JSON." }, 400);
        }
        if (parsed?.schemaVersion !== 1 || !Array.isArray(parsed?.pages)) {
          return jsonResponse({ error: "Invalid book plan." }, 422);
        }
        await env.MEDIA.put("private/book-plan.json", raw, {
          httpMetadata: { contentType: "application/json; charset=utf-8" },
        });
        return jsonResponse({ ok: true });
      }
      return jsonResponse({ error: "Method not allowed." }, 405);
    }

    // Authenticated Studio -> Murmur handoff: uploads rendered PNG/Reel to Murmur R2
    // and queues a draft post under prj_dry (@dry.ams) for human approval in Murmur.
    if (cleaned === "/api/book/murmur") {
      if (request.method !== "POST") {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      if (!(await hasValidBookSession(request, env))) {
        return jsonResponse({ error: "Unauthorized." }, 401);
      }
      const murmurUrl = (env.MURMUR_API_URL || "").trim().replace(/\/+$/, "");
      const murmurToken = (env.MURMUR_API_TOKEN || "").trim();
      if (!murmurUrl || !murmurToken) {
        return jsonResponse(
          {
            error:
              "Murmur bridge not configured yet. Set MURMUR_API_URL and MURMUR_API_TOKEN secrets on dry-archive Worker.",
          },
          503
        );
      }
      let payload;
      try {
        payload = await request.json();
      } catch {
        return jsonResponse({ error: "Invalid JSON." }, 400);
      }
      const caption = typeof payload?.caption === "string" ? payload.caption.trim() : "";
      const dataBase64 = typeof payload?.dataBase64 === "string" ? payload.dataBase64 : "";
      const filename =
        typeof payload?.filename === "string" && payload.filename.trim()
          ? payload.filename.trim()
          : "dry-studio.png";
      const contentType =
        typeof payload?.contentType === "string" && payload.contentType.trim()
          ? payload.contentType.trim()
          : "image/png";
      const aspect =
        typeof payload?.aspect === "string" && payload.aspect.trim()
          ? payload.aspect.trim()
          : "4:5";
      if (!caption || !dataBase64) {
        return jsonResponse({ error: "Missing caption or media payload." }, 422);
      }

      const authHeaders = {
        "Content-Type": "application/json",
        Authorization: `Bearer ${murmurToken}`,
      };

      const uploadResp = await fetch(`${murmurUrl}/api/media/upload`, {
        method: "POST",
        headers: authHeaders,
        body: JSON.stringify({
          projectId: "prj_dry",
          filename,
          contentType,
          dataBase64,
          aspect,
          alt: caption.split("\n")[0]?.slice(0, 240) || "Dry Amsterdam",
        }),
      });
      if (!uploadResp.ok) {
        const detail = await uploadResp.text().catch(() => "");
        return jsonResponse(
          { error: `Murmur media upload failed (${uploadResp.status}): ${detail.slice(0, 200)}` },
          502
        );
      }
      const uploaded = await uploadResp.json();
      const mediaKey = uploaded?.key || uploaded?.media?.key;
      if (!mediaKey) {
        return jsonResponse({ error: "Murmur media upload returned no key." }, 502);
      }

      const postResp = await fetch(`${murmurUrl}/api/posts`, {
        method: "POST",
        headers: authHeaders,
        body: JSON.stringify({
          projectId: "prj_dry",
          idea: caption,
          sourceKind: "manual",
          variants: [
            {
              accountId: "acc_dry_ig_brand",
              lane: "slideshow",
              targets: ["instagram"],
              text: caption,
              mediaKeys: [mediaKey],
            },
          ],
        }),
      });
      if (!postResp.ok) {
        const detail = await postResp.text().catch(() => "");
        return jsonResponse(
          { error: `Murmur post creation failed (${postResp.status}): ${detail.slice(0, 200)}` },
          502
        );
      }
      const created = await postResp.json();
      return jsonResponse({
        ok: true,
        mediaKey,
        postId: created?.post?.id || created?.id || null,
      });
    }

    if (cleaned === "/api/grids/issue") {
      return handleGridIssue(request, env, url.origin);
    }

    if (cleaned === "/api/print-files" || cleaned.startsWith("/api/print-files/")) {
      return handleLabFiles(request, env, url.origin, cleaned);
    }
    // dry.amsterdam/p/<code>: the address printed on a print. Redirects to its page.
    const printCodeMatch = cleaned.match(/^\/p\/([a-z0-9]{4})$/);
    if (printCodeMatch && isReadMethod) {
      const code = printCodeMatch[1];
      const { grids } = PRINT_CODE_RE.test(code) ? await readGrids(env) : { grids: [] };
      const grid = grids.find((g) => g.print === true && g.code === code);
      if (!grid) return handleNotFound(request, env, url.origin, { cacheControl: "no-store" });
      return withSecurityHeaders(
        new Response(null, { status: 301, headers: { Location: `/grid/${grid.id}${url.search}` } }),
        { cacheControl: "public, max-age=3600" }
      );
    }

    const labFileMatch = pathname.match(/^\/f\/([a-f0-9]{32})\/([a-z0-9][a-z0-9-]{0,80}\.(?:png|jpg))$/);
    if (labFileMatch && isReadMethod) {
      return handleLabFileDownload(request, env, labFileMatch[1], labFileMatch[2]);
    }

    if (cleaned === "/api/grids/sold") {
      return handleGridSold(request, env, url.origin);
    }

    if (cleaned === "/api/grids/asks") {
      return handleGridAsks(request, env);
    }

    if (cleaned === "/api/grids.json") {
      if (!isReadMethod) {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      const { grids } = await readGrids(env);
      return jsonResponse(
        { version: 1, grids: grids.map((grid) => publicGrid(grid, url.origin)) },
        200,
        { "Cache-Control": "public, max-age=0, must-revalidate" }
      );
    }

    // Public read-only projection of the current book dummy for the /print preview viewer.
    if (cleaned === "/api/book-preview.json") {
      if (!isReadMethod) {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      if (!env.MEDIA) {
        return jsonResponse({ exists: false, plan: null }, 200, {
          "Cache-Control": "public, max-age=60, stale-while-revalidate=300",
        });
      }
      const obj = await env.MEDIA.get("private/book-plan.json");
      if (!obj) {
        return jsonResponse({ exists: false, plan: null }, 200, {
          "Cache-Control": "public, max-age=60, stale-while-revalidate=300",
        });
      }
      try {
        const parsed = JSON.parse(await obj.text());
        if (parsed?.schemaVersion !== 1 || !Array.isArray(parsed?.pages)) {
          return jsonResponse({ exists: false, plan: null }, 200, {
            "Cache-Control": "public, max-age=60, stale-while-revalidate=300",
          });
        }
        const publicPlan = {
          schemaVersion: 1,
          updatedAt: parsed.updatedAt || new Date().toISOString(),
          title: typeof parsed.title === "string" ? parsed.title : siteCopy.siteName,
          coverSpecimenId:
            typeof parsed.coverSpecimenId === "string" ? parsed.coverSpecimenId : null,
          targetPages:
            typeof parsed.targetPages === "number" ? parsed.targetPages : parsed.pages.length,
          grouping: parsed.grouping || "bagOrigin",
          preset: parsed.preset || "editorial100",
          facingAlignment: parsed.facingAlignment || "gutter",
          scaleMatching: parsed.scaleMatching || "cluster",
          separateNightSection:
            typeof parsed.separateNightSection === "boolean"
              ? parsed.separateNightSection
              : true,
          pages: parsed.pages,
          pinnedHeroIds: Array.isArray(parsed.pinnedHeroIds) ? parsed.pinnedHeroIds : [],
          pinned2x2Ids: Array.isArray(parsed.pinned2x2Ids) ? parsed.pinned2x2Ids : [],
          excludedIds: Array.isArray(parsed.excludedIds) ? parsed.excludedIds : [],
          customTexts:
            parsed.customTexts && typeof parsed.customTexts === "object"
              ? parsed.customTexts
              : undefined,
        };
        return textResponse(
          request.method === "HEAD" ? null : JSON.stringify({ exists: true, plan: publicPlan }),
          "application/json; charset=utf-8",
          200,
          { cacheControl: "public, max-age=60, stale-while-revalidate=300" }
        );
      } catch {
        return jsonResponse({ exists: false, plan: null }, 200, {
          "Cache-Control": "public, max-age=60, stale-while-revalidate=300",
        });
      }
    }

    // Protect /book and /studio/* (and their static RSC/HTML variants) behind the publish token cookie.
    const isProtectedStudioPath =
      cleaned === "/book" ||
      cleaned === "/book.html" ||
      cleaned === "/book.txt" ||
      cleaned.startsWith("/book/") ||
      cleaned === "/studio" ||
      cleaned === "/studio.html" ||
      cleaned === "/studio.txt" ||
      cleaned.startsWith("/studio/");
    if (isProtectedStudioPath) {
      if (!(await hasValidBookSession(request, env))) {
        const hasError = url.searchParams.get("err") === "1";
        return textResponse(
          request.method === "HEAD" ? null : renderBookLoginHtml(hasError),
          "text/html; charset=utf-8",
          401,
          { cacheControl: "no-store", robotsTag: "noindex, nofollow" }
        );
      }
      if (cleaned === "/studio" || cleaned === "/studio.html") {
        return Response.redirect(new URL("/studio/book", url.origin).toString(), 302);
      }
    }

    // Authenticated publish API endpoints.
    if (pathname.startsWith("/api/publish")) {
      return handlePublishApi(request, env, pathname);
    }

    // Public live manifest.
    if (pathname === "/api/specimens.json") {
      if (!isReadMethod) {
        return jsonResponse({ error: "Method not allowed." }, 405);
      }
      const { rawText, etag } = await readLiveBundle(env);
      if (matchesIfNoneMatch(request.headers.get("If-None-Match"), etag)) {
        return withSecurityHeaders(
          new Response(null, {
            status: 304,
            headers: {
              ETag: etag,
              "Cache-Control": "public, max-age=0, must-revalidate",
            },
          })
        );
      }
      return textResponse(
        request.method === "HEAD" ? null : rawText,
        "application/json; charset=utf-8",
        200,
        {
          etag,
          cacheControl: "public, max-age=0, must-revalidate",
        }
      );
    }

    // Public live R2 media variants.
    const gridShareMatch = pathname.match(/^\/media\/grids\/([a-f0-9]{8})\/share\.jpg$/);
    if (gridShareMatch) {
      if (!isReadMethod || !env.MEDIA) {
        return textResponse("Not found", "text/plain; charset=utf-8", 404);
      }
      const object = await env.MEDIA.get(`grids/${gridShareMatch[1]}/share.jpg`);
      if (!object) {
        return textResponse("Not found", "text/plain; charset=utf-8", 404, { cacheControl: "no-store" });
      }
      return withSecurityHeaders(
        new Response(request.method === "HEAD" ? null : object.body, {
          status: 200,
          headers: { "Content-Type": "image/jpeg", ETag: object.httpEtag || "" },
        }),
        { cacheControl: "public, max-age=86400, immutable" }
      );
    }

    const publicMediaMatch = pathname.match(
      /^\/media\/images\/([a-z0-9-]{1,64})\/(master\.jpg|1600\.jpg|800\.jpg)$/
    );
    if (publicMediaMatch) {
      if (!isReadMethod) {
        return textResponse("Method not allowed", "text/plain; charset=utf-8", 405);
      }
      if (!env.MEDIA) {
        return textResponse("Not found", "text/plain; charset=utf-8", 404);
      }
      const [, slug, variant] = publicMediaMatch;
      const key = `images/${slug}/${variant}`;
      const object =
        request.method === "HEAD" ? await env.MEDIA.head(key) : await env.MEDIA.get(key);
      if (!object) {
        return textResponse("Not found", "text/plain; charset=utf-8", 404, {
          cacheControl: "no-store",
        });
      }
      if (matchesIfNoneMatch(request.headers.get("If-None-Match"), object.httpEtag)) {
        return withSecurityHeaders(
          new Response(null, {
            status: 304,
            headers: {
              ETag: object.httpEtag,
              "Cache-Control": "public, max-age=3600, stale-while-revalidate=86400",
            },
          })
        );
      }
      const headers = new Headers();
      headers.set("Content-Type", object.httpMetadata?.contentType || "image/jpeg");
      if (object.httpEtag) {
        headers.set("ETag", object.httpEtag);
      }
      if (typeof object.size === "number") {
        headers.set("Content-Length", String(object.size));
      }
      return withSecurityHeaders(
        new Response(request.method === "HEAD" ? null : object.body, {
          status: 200,
          headers,
        }),
        { cacheControl: "public, max-age=3600, stale-while-revalidate=86400" }
      );
    }

    const { locale: routeLocale, path: bareCleaned } = stripLocalePrefix(cleaned);

    // Dynamic discovery & Markdown twins backed by live R2 data.
    if (
      isReadMethod &&
      (cleaned === "/nl.md" ||
        bareCleaned === "/index.md" ||
        bareCleaned === "/map.md" ||
        bareCleaned === "/about.md" ||
        bareCleaned === "/print.md" ||
        bareCleaned === "/prints.md" ||
        cleaned === "/sitemap.xml" ||
        cleaned === "/feed.xml" ||
        cleaned === "/robots.txt" ||
        cleaned === "/llms.txt" ||
        cleaned === "/llms-full.txt" ||
        /^\/specimen\/([a-z0-9-]+)\.md$/i.test(bareCleaned))
    ) {
      const [{ bundle }, taxonomy] = await Promise.all([
        readLiveBundle(env),
        loadInternalAssetJson(env, "/_taxonomy.json", url.origin, FALLBACK_TAXONOMY),
      ]);

      const headBody = (content) => (request.method === "HEAD" ? null : content);

      if (cleaned === "/robots.txt") {
        return textResponse(headBody(buildRobotsTxt(url.origin)), "text/plain; charset=utf-8", 200, {
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }
      if (cleaned === "/sitemap.xml") {
        return textResponse(
          headBody(buildSitemapXml(bundle, url.origin)),
          "application/xml; charset=utf-8",
          200,
          { cacheControl: "public, max-age=0, must-revalidate" }
        );
      }
      if (cleaned === "/feed.xml") {
        return textResponse(
          headBody(buildFeedXml(bundle, taxonomy, url.origin)),
          "application/rss+xml; charset=utf-8",
          200,
          { cacheControl: "public, max-age=300, stale-while-revalidate=3600" }
        );
      }
      if (cleaned === "/llms.txt") {
        return textResponse(headBody(buildLlmsTxt(bundle, url.origin)), "text/plain; charset=utf-8", 200, {
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }
      if (cleaned === "/llms-full.txt") {
        return textResponse(
          headBody(buildLlmsFullTxt(bundle, taxonomy, url.origin)),
          "text/plain; charset=utf-8",
          200,
          { cacheControl: "public, max-age=0, must-revalidate" }
        );
      }
      if (cleaned === "/nl.md" || bareCleaned === "/index.md") {
        const mdLocale = cleaned === "/nl.md" ? "nl" : routeLocale;
        return textResponse(
          headBody(buildIndexMarkdown(bundle, taxonomy, url.origin, mdLocale)),
          "text/markdown; charset=utf-8",
          200,
          { includeVaryAccept: true, cacheControl: "public, max-age=0, must-revalidate" }
        );
      }
      if (bareCleaned === "/map.md") {
        return textResponse(headBody(buildMapMarkdown(bundle, routeLocale)), "text/markdown; charset=utf-8", 200, {
          includeVaryAccept: true,
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }
      if (bareCleaned === "/about.md") {
        return textResponse(headBody(buildAboutMarkdown(bundle, routeLocale)), "text/markdown; charset=utf-8", 200, {
          includeVaryAccept: true,
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }
      if (bareCleaned === "/prints.md") {
        const { grids } = await readGrids(env);
        return textResponse(headBody(buildPrintsMarkdown(grids, url.origin, routeLocale)), "text/markdown; charset=utf-8", 200, {
          includeVaryAccept: true,
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }
      if (bareCleaned === "/print.md") {
        return textResponse(headBody(buildPrintMarkdown(bundle, routeLocale)), "text/markdown; charset=utf-8", 200, {
          includeVaryAccept: true,
          cacheControl: "public, max-age=0, must-revalidate",
        });
      }

      const mdMatch = bareCleaned.match(/^\/specimen\/([a-z0-9-]+)\.md$/i);
      if (mdMatch) {
        const rawKey = mdMatch[1];
        if (rawKey === "_empty") {
          return handleNotFound(request, env, url.origin, {
            includeVaryAccept: true,
            robotsTag: "noindex, nofollow",
          });
        }
        const specimens = sortSpecimensNewest(bundle.specimens || []);
        const index = findSpecimenIndexByKey(specimens, rawKey);
        if (index < 0) {
          return handleNotFound(request, env, url.origin, { includeVaryAccept: true });
        }
        const specimen = specimens[index];
        const canonicalKey = publicSpecimenKey(specimen);
        if (rawKey.toLowerCase() !== canonicalKey) {
          return redirectPermanent(`${url.origin}${localizePath(`/specimen/${canonicalKey}.md`, routeLocale)}`);
        }
        return textResponse(
          headBody(buildSpecimenMarkdown(specimen, taxonomy, routeLocale)),
          "text/markdown; charset=utf-8",
          200,
          { includeVaryAccept: true, cacheControl: "public, max-age=0, must-revalidate" }
        );
      }
    }

    // Issued grid page (/grid/:id and /nl/grid/:id), adr/0009.
    const gridRouteMatch = bareCleaned.match(/^\/grid\/([a-z0-9]+)$/i);
    if (gridRouteMatch && isReadMethod) {
      const gridId = gridRouteMatch[1].toLowerCase();
      if (!GRID_ID_RE.test(gridId)) {
        return handleNotFound(request, env, url.origin, { includeVaryAccept: true });
      }
      const [{ bundle }, { grids }, taxonomy, shellAssets] = await Promise.all([
        readLiveBundle(env),
        readGrids(env),
        loadInternalAssetJson(env, "/_taxonomy.json", url.origin, FALLBACK_TAXONOMY),
        loadInternalAssetJson(env, "/_shell-assets.json", url.origin, { stylesheets: [] }),
      ]);
      const grid = grids.find((item) => item.id === gridId);
      if (!grid) {
        return handleNotFound(request, env, url.origin, { includeVaryAccept: true });
      }
      const byId = new Map((bundle.specimens || []).map((s) => [s.id, s]));
      const plates = (grid.plateIds || []).map((id) => byId.get(id)).filter(Boolean);
      const html = renderGridHtml({
        bundle,
        grid,
        plates,
        taxonomy,
        stylesheets: shellAssets.stylesheets || [],
        origin: url.origin,
        locale: routeLocale,
        asked: url.searchParams.get("asked"),
      });
      return textResponse(request.method === "HEAD" ? null : html, "text/html; charset=utf-8", 200, {
        includeVaryAccept: true,
        cacheControl: "public, max-age=0, must-revalidate",
      });
    }

    // Dynamic SSR Specimen detail route (/specimen/:key and /nl/specimen/:key).
    const specimenRouteMatch = bareCleaned.match(/^\/specimen\/([a-z0-9-]+)$/i);
    if (specimenRouteMatch) {
      const rawKey = specimenRouteMatch[1];
      if (rawKey === "_empty") {
        return handleNotFound(request, env, url.origin, {
          includeVaryAccept: true,
          robotsTag: "noindex, nofollow",
        });
      }

      const [{ bundle }, taxonomy, shellAssets, weatherData, { grids }] = await Promise.all([
        readLiveBundle(env),
        loadInternalAssetJson(env, "/_taxonomy.json", url.origin, FALLBACK_TAXONOMY),
        loadInternalAssetJson(env, "/_shell-assets.json", url.origin, { stylesheets: [] }),
        loadInternalAssetJson(env, "/_weather.json", url.origin, { days: {} }),
        readGrids(env),
      ]);
      const weatherDays = weatherData?.days || null;

      const specimens = sortSpecimensNewest(bundle.specimens || []);
      const index = findSpecimenIndexByKey(specimens, rawKey);
      if (index < 0) {
        return handleNotFound(request, env, url.origin, { includeVaryAccept: true });
      }

      const specimen = specimens[index];
      const canonicalKey = publicSpecimenKey(specimen);
      if (rawKey.toLowerCase() !== canonicalKey) {
        const suffix = wantsMarkdown(request) ? ".md" : "";
        return redirectPermanent(`${url.origin}${localizePath(`/specimen/${canonicalKey}${suffix}`, routeLocale)}`);
      }

      if (wantsMarkdown(request)) {
        return textResponse(
          request.method === "HEAD" ? null : buildSpecimenMarkdown(specimen, taxonomy, routeLocale, weatherDays),
          "text/markdown; charset=utf-8",
          200,
          { includeVaryAccept: true, cacheControl: "public, max-age=0, must-revalidate" }
        );
      }

      const html = renderSpecimenHtml({
        bundle,
        specimen,
        index,
        specimens,
        taxonomy,
        stylesheets: shellAssets.stylesheets || [],
        origin: url.origin,
        shareImage: await pickShareImage(env, specimen),
        locale: routeLocale,
        weatherDays,
        grids,
      });

      return textResponse(
        request.method === "HEAD" ? null : html,
        "text/html; charset=utf-8",
        200,
        { includeVaryAccept: true, cacheControl: "public, max-age=0, must-revalidate" }
      );
    }

    // Markdown negotiation for /, /map, /about, /print (and /nl equivalents).
    const isTopLevelTwinRoute =
      bareCleaned === "/" ||
      bareCleaned === "/map" ||
      bareCleaned === "/about" ||
      bareCleaned === "/print" ||
      bareCleaned === "/prints";
    if (isReadMethod && isTopLevelTwinRoute && wantsMarkdown(request)) {
      const [{ bundle }, taxonomy] = await Promise.all([
        readLiveBundle(env),
        loadInternalAssetJson(env, "/_taxonomy.json", url.origin, FALLBACK_TAXONOMY),
      ]);
      const md =
        bareCleaned === "/prints"
          ? buildPrintsMarkdown((await readGrids(env)).grids, url.origin, routeLocale)
          : bareCleaned === "/"
          ? buildIndexMarkdown(bundle, taxonomy, url.origin, routeLocale)
          : bareCleaned === "/map"
            ? buildMapMarkdown(bundle, routeLocale)
            : bareCleaned === "/print"
              ? buildPrintMarkdown(bundle, routeLocale)
              : buildAboutMarkdown(bundle, routeLocale);
      return textResponse(
        request.method === "HEAD" ? null : md,
        "text/markdown; charset=utf-8",
        200,
        { includeVaryAccept: true, cacheControl: "public, max-age=0, must-revalidate" }
      );
    }

    // Clean filter URLs: /origin/albert-heijn (and /nl/origin/albert-heijn)
    // serve the archive shell; the grid reads its filters from the path.
    // Old /?origin=… links redirect.
    if (isReadMethod && bareCleaned === "/") {
      const legacy = facetValuesFromQuery(url.searchParams);
      if (legacy) {
        const sort = url.searchParams.get("sort");
        const target =
          localizePath(buildFacetPath(legacy), routeLocale) +
          (sort ? `?sort=${encodeURIComponent(sort)}` : "");
        return redirectPermanent(`${url.origin}${target}`);
      }
    }
    if (isReadMethod && parseFacetPath(bareCleaned)) {
      const shellPath = routeLocale === "nl" ? "/nl" : "/";
      const shellUrl = new URL(shellPath, url.origin);
      const shellRes = await env.ASSETS.fetch(new Request(shellUrl.toString(), { method: request.method }));
      if (routeLocale === "nl" && request.method !== "HEAD") {
        const ct = shellRes.headers.get("Content-Type") || "";
        if (ct.toLowerCase().includes("text/html")) {
          const text = (await shellRes.text()).replace(/<html\s+lang="en"/i, '<html lang="nl"');
          return withSecurityHeaders(
            new Response(text, { status: shellRes.status, headers: shellRes.headers }),
            { includeVaryAccept: false }
          );
        }
      }
      return withSecurityHeaders(shellRes, { includeVaryAccept: false });
    }

    // 4-character print short code redirect: /:code (or /nl/:code) -> /specimen/:key.
    const shortCodeMatch = isReadMethod && bareCleaned.match(/^\/([0-9a-hjkmnp-tv-z]{4})$/i);
    if (shortCodeMatch && SHORT_CODE_RE.test(shortCodeMatch[1])) {
      const targetCode = shortCodeMatch[1].toLowerCase();
      const { bundle } = await readLiveBundle(env);
      const match = (bundle.specimens || []).find(
        (s) => shortPrintCode(s) === targetCode
      );
      if (match) {
        const dest = localizePath(`/specimen/${publicSpecimenKey(match)}`, routeLocale);
        return redirectPermanent(`${url.origin}${dest}`);
      }
    }

    // Static assets shell fallback.
    const assetRes = await env.ASSETS.fetch(request);
    if (routeLocale === "nl" && request.method !== "HEAD") {
      const ct = assetRes.headers.get("Content-Type") || "";
      if (ct.toLowerCase().includes("text/html")) {
        const text = (await assetRes.text()).replace(/<html\s+lang="en"/i, '<html lang="nl"');
        return withSecurityHeaders(
          new Response(text, { status: assetRes.status, headers: assetRes.headers }),
          {
            includeVaryAccept: isTopLevelTwinRoute,
            robotsTag: cleaned === "/book" ? "noindex, nofollow" : null,
          }
        );
      }
    }
    return withSecurityHeaders(assetRes, {
      includeVaryAccept: isTopLevelTwinRoute,
      robotsTag: cleaned === "/book" ? "noindex, nofollow" : null,
    });
  }
}
