#!/usr/bin/env node
/**
 * Generates a 10-day themed typology grid campaign for Dry Amsterdam from the
 * live archive, renders crisp 1080x1350 pure photo grid PNGs via @resvg/resvg-js,
 * uploads them to Murmur, and queues daily scheduled posts under a Murmur Wave
 * ("Dry Vol. I Launch") for human approval in Murmur.app.
 *
 * Idempotent: uses stable `sourceRef` + `upsertBySourceRef: true` so re-running
 * updates existing campaign posts instead of duplicating them.
 *
 * Usage:
 *   cd web && node scripts/queue-murmur-campaign.mjs [--dry-run] [--start-date=YYYY-MM-DD]
 */

import { execSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const WEB_DIR = path.resolve(__dirname, "..");

const DRY_ORIGIN = process.env.DRY_ORIGIN || "https://dry.amsterdam";
const MURMUR_URL = (
  process.env.MURMUR_API_URL || "https://murmur-dev.mz-508.workers.dev"
).replace(/\/+$/, "");

const isDryRun = process.argv.includes("--dry-run");
const startArg = process.argv.find((a) => a.startsWith("--start-date="));

function loadMurmurToken() {
  if (process.env.MURMUR_API_TOKEN) return process.env.MURMUR_API_TOKEN.trim();
  try {
    const out = execSync(
      'security find-generic-password -s "com.centaurlabs.murmur" -w',
      { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }
    ).trim();
    if (out) return out;
  } catch {
    // Fall back to .dev.vars if present
  }
  const devVars = "/Users/mz/Dev/Murmur/murmur/backend/.dev.vars";
  if (fs.existsSync(devVars)) {
    const line = fs
      .readFileSync(devVars, "utf8")
      .split("\n")
      .find((l) => l.startsWith("MURMUR_DEV_TOKEN="));
    if (line) return line.split("=").slice(1).join("=").trim().replace(/^"|"$/g, "");
  }
  return "";
}

function sharpnessScore(s) {
  let score = 0;
  if (!s.framing?.belowResolutionFloor) score += 1200;
  score += Math.min(400, Math.round((s.framing?.effectiveLongEdgePx || 0) / 10));
  const zoom = s.camera?.digitalZoomRatio ?? 1;
  if (zoom > 1.2) score -= Math.round((zoom - 1.2) * 220);
  if (s.ml?.bagOriginSource === "human") score += 200;
  if (s.taxonomy?.bagOrigin) score += 80;
  if (s.taxonomy?.bikeBrand) score += 40;
  return score;
}

function hexHueSort(hex) {
  if (!hex || !/^#[0-9a-fA-F]{6}$/.test(hex)) return 999;
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const d = max - min;
  if (d < 0.08) return 400 + Math.round(max * 100);
  let h = 0;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return Math.round(h * 360);
}

function timeOfDayFor(iso) {
  const dt = new Date(iso);
  if (Number.isNaN(dt.getTime())) return "afternoon";
  const h = Number(
    new Intl.DateTimeFormat("en-GB", {
      hour: "2-digit",
      hour12: false,
      timeZone: "Europe/Amsterdam",
    }).format(dt)
  );
  if (h >= 6 && h < 12) return "morning";
  if (h >= 12 && h < 17) return "afternoon";
  if (h >= 17 && h < 21) return "evening";
  return "night";
}

function hoodName(s) {
  return (
    s.location?.buurtName ||
    s.location?.wijkName ||
    s.location?.stadsdeelName ||
    "Amsterdam"
  );
}

const CAMPAIGN_DAYS = [
  {
    id: "day01-vanmoof-ah-left",
    title: "9 VanMoofs · Appie ←",
    cols: 3,
    count: 9,
    filter: (s) =>
      !s.framing?.belowResolutionFloor &&
      s.taxonomy?.bagOrigin === "albert-heijn" &&
      s.taxonomy?.bikeBrand === "vanmoof" &&
      s.taxonomy?.saddleFacing === "left",
    caption: (plates, hoods, span, dryCount) =>
      `9 VanMoofs with Albert Heijn bags, all facing left.\nPhotographed on foot in ${hoods} (${span}).\n${dryCount} of 9 were shot on completely dry days.\n\ndry.amsterdam`,
  },
  {
    id: "day02-dry-days",
    title: "9 Dry days",
    cols: 3,
    count: 9,
    filter: (s, weather) => {
      if (s.framing?.belowResolutionFloor) return false;
      const w = weather?.days?.[s.capturedAt?.slice(0, 10)];
      return w && w.mm < 0.2;
    },
    caption: (_plates, hoods, span) =>
      `9 covered saddles photographed on days when it did not rain at all (< 0.2 mm).\nAcross the whole archive, 43% of sightings happened on dry days. The bags just stay on.\n${hoods} (${span}).\n\ndry.amsterdam/print`,
  },
  {
    id: "day03-jumbo-yellow",
    title: "9 Jumbo yellow",
    cols: 3,
    count: 9,
    filter: (s) => s.taxonomy?.bagOrigin === "jumbo",
    caption: (_plates, hoods, span, dryCount) =>
      `09 plates · Jumbo yellow\nThe second most common supermarket bag on Amsterdam saddles.\n${hoods} (${span}) · ${dryCount} of 9 on dry days.\n\ndry.amsterdam`,
  },
  {
    id: "day04-riders",
    title: "4 Riders",
    cols: 2,
    count: 4,
    filter: (s) => s.taxonomy?.bikeState === "mounted",
    caption: (_plates, hoods, span) =>
      `4 riders who left the plastic bag right on the saddle while riding.\nPhotographed on foot in ${hoods} (${span}).\n\ndry.amsterdam`,
  },
  {
    id: "day05-vanmoof-ah-right",
    title: "9 VanMoofs · Appie →",
    cols: 3,
    count: 9,
    filter: (s) =>
      !s.framing?.belowResolutionFloor &&
      s.taxonomy?.bagOrigin === "albert-heijn" &&
      s.taxonomy?.bikeBrand === "vanmoof" &&
      s.taxonomy?.saddleFacing === "right",
    caption: (_plates, hoods, span) =>
      `9x Albert Heijn op VanMoof, allemaal naar rechts.\nGefotografeerd te voet in ${hoods} (${span}).\n\ndry.amsterdam/nl`,
  },
  {
    id: "day06-dirk-red",
    title: "4 Dirk red",
    cols: 2,
    count: 4,
    filter: (s) => s.taxonomy?.bagOrigin === "dirk",
    caption: (_plates, hoods, span) =>
      `04 plates · Dirk red\n${hoods} (${span}).\nFrom Volume I of Dry Amsterdam.\n\ndry.amsterdam/print`,
  },
  {
    id: "day07-after-dark",
    title: "4 After dark",
    cols: 2,
    count: 4,
    filter: (s) => timeOfDayFor(s.capturedAt) === "night",
    caption: (_plates, hoods, span) =>
      `4 Amsterdam saddles after dark.\nPhotographed on foot in ${hoods} (${span}).\n\ndry.amsterdam`,
  },
  {
    id: "day08-lidl",
    title: "4 Lidl",
    cols: 2,
    count: 4,
    filter: (s) => s.taxonomy?.bagOrigin === "lidl",
    caption: (_plates, hoods, span) =>
      `04 plates · Lidl\n${hoods} (${span}).\nSorted by an on-device Apple Vision model trained only on hand-verified sightings.\n\ndry.amsterdam`,
  },
  {
    id: "day09-white-clear",
    title: "9 Clear & white plastic",
    cols: 3,
    count: 9,
    filter: (s) =>
      !s.framing?.belowResolutionFloor &&
      (s.taxonomy?.bagColor === "white" || s.taxonomy?.bagOrigin === "produce"),
    caption: (_plates, hoods, span) =>
      `9 unbranded white and clear plastic bags doing the same quiet work.\n${hoods} (${span}).\n\ndry.amsterdam`,
  },
  {
    id: "day10-spectrum-4x4",
    title: "16 Colour spectrum",
    cols: 4,
    count: 16,
    sort: "color",
    filter: (s) => !s.framing?.belowResolutionFloor && Boolean(s.ml?.dominantColorHex),
    caption: (_plates, _hoods, span) =>
      `16 Amsterdam e-bike saddles sorted by dominant bag colour (${span}).\nFlip through the full 100-page Volume I draft at dry.amsterdam/print`,
  },
];

async function renderGridPng(plates, cols) {
  const W = 1080;
  const H = 1350;
  const pad = 16;
  const gap = cols === 2 ? 16 : cols === 3 ? 12 : 10;
  const availW = W - pad * 2;
  const availH = H - pad * 2;
  const cellW = Math.floor((availW - gap * (cols - 1)) / cols);
  const cellH = Math.floor(cellW * 1.25);
  const totalH = cellH * cols + gap * (cols - 1);
  const scale = totalH > availH ? availH / totalH : 1;
  const drawW = Math.floor(cellW * scale);
  const drawH = Math.floor(cellH * scale);
  const gridW = drawW * cols + gap * (cols - 1);
  const gridH = drawH * cols + gap * (cols - 1);
  const x0 = Math.floor((W - gridW) / 2);
  const y0 = Math.floor((H - gridH) / 2);

  // Fetch plates as base64 data URIs
  const dataUris = await Promise.all(
    plates.map(async (s) => {
      const rel = cols <= 2 ? s.images.w1600 : s.images.w800;
      const url = rel.startsWith("http")
        ? rel
        : `${DRY_ORIGIN}/media/${rel.replace(/^\/+/, "")}`;
      const res = await fetch(url);
      if (!res.ok) throw new Error(`Failed to fetch ${url}: ${res.status}`);
      const buf = Buffer.from(await res.arrayBuffer());
      return `data:image/jpeg;base64,${buf.toString("base64")}`;
    })
  );

  const cells = dataUris
    .map((uri, i) => {
      const r = Math.floor(i / cols);
      const c = i % cols;
      const x = x0 + c * (drawW + gap);
      const y = y0 + r * (drawH + gap);
      return `<image x="${x}" y="${y}" width="${drawW}" height="${drawH}" href="${uri}" preserveAspectRatio="xMidYMid slice" /><rect x="${x + 0.5}" y="${y + 0.5}" width="${drawW - 1}" height="${drawH - 1}" fill="none" stroke="rgba(17,17,17,0.12)" stroke-width="1" />`;
    })
    .join("");

  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}"><rect width="${W}" height="${H}" fill="#f4f3ef" />${cells}</svg>`;
  const resvg = new Resvg(svg, { fitTo: { mode: "width", value: W } });
  return resvg.render().asPng();
}

function summarizePlates(plates, weather) {
  const hoodCounts = new Map();
  for (const p of plates) {
    const h = hoodName(p);
    if (h && h !== "Amsterdam") hoodCounts.set(h, (hoodCounts.get(h) || 0) + 1);
  }
  const topHoods = [...hoodCounts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 3)
    .map(([h]) => h);
  const hoods =
    topHoods.length >= 2
      ? `${topHoods.slice(0, -1).join(", ")} and ${topHoods[topHoods.length - 1]}`
      : topHoods[0] || "Amsterdam";

  const years = plates
    .map((p) => p.capturedAt?.slice(0, 4))
    .filter(Boolean)
    .sort();
  const span =
    years.length > 0
      ? years[0] === years[years.length - 1]
        ? years[0]
        : `${years[0]}-${years[years.length - 1]}`
      : "2024-2026";

  let dryCount = 0;
  for (const p of plates) {
    const w = weather?.days?.[p.capturedAt?.slice(0, 10)];
    if (w && w.mm < 0.2) dryCount += 1;
  }
  return { hoods, span, dryCount };
}

async function main() {
  const token = loadMurmurToken();
  if (!isDryRun && !token) {
    throw new Error("Missing MURMUR_API_TOKEN (not found in env, Keychain, or .dev.vars).");
  }

  const bundle = await (await fetch(`${DRY_ORIGIN}/api/specimens.json`)).json();
  const specimens = bundle.specimens || [];
  const weatherPath = path.join(WEB_DIR, "data", "amsterdam-weather.json");
  const weather = fs.existsSync(weatherPath)
    ? JSON.parse(fs.readFileSync(weatherPath, "utf8"))
    : null;

  const baseDate = startArg
    ? new Date(`${startArg.split("=")[1]}T10:00:00Z`)
    : new Date(Date.now() + 86_400_000);
  baseDate.setUTCHours(10, 0, 0, 0); // 11:00 Amsterdam CET

  const startDateIso = baseDate.toISOString().slice(0, 10);
  const endDateIso = new Date(
    baseDate.getTime() + (CAMPAIGN_DAYS.length - 1) * 86_400_000
  )
    .toISOString()
    .slice(0, 10);

  const authHeaders = {
    "Content-Type": "application/json",
    Authorization: `Bearer ${token}`,
    "X-Murmur-Actor-Kind": "agent",
    "X-Murmur-Actor-Id": "dry-studio-campaign",
    "X-Murmur-Actor-Name": "Dry Studio",
  };

  let waveId = "wave_dry_vol1_launch";
  if (!isDryRun) {
    const waveResp = await fetch(`${MURMUR_URL}/api/waves`, {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        id: waveId,
        projectId: "prj_dry",
        name: "Dry Vol. I Launch (10-day IG grid series)",
        message:
          "Daily themed typology grids from Dry Amsterdam Volume I (2024-2026) driving interest to dry.amsterdam/print.",
        why: "Seed @dry.ams with cohesive 2x2/3x3/4x4 typology walls instead of one-off bike snapshots.",
        goal: "Test organic Instagram shares/saves and drive Volume I print waitlist signups.",
        startDate: startDateIso,
        endDate: endDateIso,
        status: "planned",
      }),
    });
    if (!waveResp.ok) {
      throw new Error(`Wave upsert failed (${waveResp.status}): ${await waveResp.text()}`);
    }
    const waveJson = await waveResp.json();
    waveId = waveJson?.wave?.id || waveJson?.id || waveId;
    console.log(`Wave ready: ${waveId} (${startDateIso} .. ${endDateIso})`);
  }

  let queued = 0;
  for (let i = 0; i < CAMPAIGN_DAYS.length; i += 1) {
    const day = CAMPAIGN_DAYS[i];
    let pool = specimens.filter((s) => day.filter(s, weather));
    if (day.sort === "color") {
      pool.sort((a, b) => hexHueSort(a.ml?.dominantColorHex) - hexHueSort(b.ml?.dominantColorHex));
    } else {
      pool.sort((a, b) => sharpnessScore(b) - sharpnessScore(a));
    }
    const plates = pool.slice(0, day.count);
    if (plates.length < day.count) {
      console.warn(`Skipping ${day.id}: only ${plates.length}/${day.count} matching plates.`);
      continue;
    }

    const { hoods, span, dryCount } = summarizePlates(plates, weather);
    const caption = day.caption(plates, hoods, span, dryCount);
    const scheduledFor = new Date(baseDate.getTime() + i * 86_400_000).toISOString();

    if (isDryRun) {
      console.log(`[dry-run] Day ${i + 1} (${scheduledFor.slice(0, 10)}) ${day.title} -> ${plates.length} plates`);
      continue;
    }

    const pngBuf = await renderGridPng(plates, day.cols);
    const dataBase64 = `data:image/png;base64,${pngBuf.toString("base64")}`;

    const uploadResp = await fetch(`${MURMUR_URL}/api/media/upload`, {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        projectId: "prj_dry",
        filename: `dry-${day.id}-${day.cols}x${day.cols}.png`,
        contentType: "image/png",
        dataBase64,
        aspect: "4:5",
        alt: `${day.title} — Dry Amsterdam`,
      }),
    });
    if (!uploadResp.ok) {
      throw new Error(`Upload failed for ${day.id}: ${uploadResp.status} ${await uploadResp.text()}`);
    }
    const uploaded = await uploadResp.json();
    const mediaKey = uploaded?.key || uploaded?.media?.key;

    const postResp = await fetch(`${MURMUR_URL}/api/posts`, {
      method: "POST",
      headers: authHeaders,
      body: JSON.stringify({
        projectId: "prj_dry",
        waveId,
        sourceKind: "topic",
        sourceRef: `dry-vol1:${day.id}`,
        upsertBySourceRef: true,
        scheduledFor,
        idea: `${day.title}\n\n${caption}`,
        mediaKeys: [mediaKey],
        variants: [
          {
            accountId: "acc_dry_ig_brand",
            lane: "slideshow",
            targets: ["instagram"],
            title: day.title,
            text: caption,
            mediaKeys: [mediaKey],
          },
        ],
      }),
    });
    if (!postResp.ok) {
      throw new Error(`Post upsert failed for ${day.id}: ${postResp.status} ${await postResp.text()}`);
    }
    queued += 1;
    console.log(`Queued Day ${i + 1} (${scheduledFor.slice(0, 10)} 11:00 CET): ${day.title} [${mediaKey}]`);
  }

  console.log(`Done: ${queued} daily posts queued in Murmur wave ${waveId}.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
