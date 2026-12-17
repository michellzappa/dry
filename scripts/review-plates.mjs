#!/usr/bin/env node
// Reviews published plates with Claude and writes the results to reviewed-tags.json
// in Dry's Application Support folder (adr/0014, adr/0017).
//
// For each plate without a bag box it asks for: bag store, bag colour, bike brand,
// saddle facing, whether the bag is on the saddle, and a box around the bag. The
// reviewer never sees the current tags. Tags already in the file stay; boxes and
// the on-saddle answer are added. Dry.app reads the file at launch.
//
//   node scripts/review-plates.mjs            review every plate without a box
//   node scripts/review-plates.mjs --limit 20 review at most 20 plates
//   node scripts/review-plates.mjs --dry-run  list the plates, change nothing
//
// Runs `claude -p` on this Mac. The plates are public and EXIF-stripped.

import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SITE = "https://dry.amsterdam";
const BATCH = 10;
const PARALLEL = 3;
const MODEL = process.env.DRY_REVIEW_MODEL || "sonnet";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const appSupport = path.join(os.homedir(), "Library/Application Support/Dry");
const reviewPath = path.join(appSupport, "reviewed-tags.json");
const backupPath = path.join(appSupport, "dry-library-backup.json");

const args = process.argv.slice(2);
const dryRun = args.includes("--dry-run");
const limitArg = args.indexOf("--limit");
const limit = limitArg >= 0 ? Number(args[limitArg + 1]) : Infinity;

const taxonomy = JSON.parse(fs.readFileSync(path.join(repoRoot, "spec/taxonomy.json"), "utf8"));
const ids = (key) => taxonomy[key].map((o) => o.id);
const allowed = {
  bagOrigin: ids("bagOrigin"),
  bagColor: ids("bagColor"),
  bikeBrand: ids("bikeBrand"),
  saddleFacing: ids("saddleFacing"),
};

function readJSON(file, fallback) {
  try {
    return JSON.parse(fs.readFileSync(file, "utf8"));
  } catch {
    return fallback;
  }
}

function writeReview(review) {
  const tmp = `${reviewPath}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(review, null, 2) + "\n");
  fs.renameSync(tmp, reviewPath);
}

/** The prompt. It names the allowed values and never the current tags. */
function promptFor(files) {
  return `You review photos of parked bikes in Amsterdam with a plastic bag over the saddle.
Use the Read tool to look at each of these files: ${files.join(", ")}.

For each photo, answer about the main bike, the one whose saddle is nearest the centre:
- bagOrigin: the store or kind of bag. One of: ${allowed.bagOrigin.join(", ")}. "produce" is a thin roll bag for fruit, "unbranded" a plain bag with no print, "other" a printed bag from a store not in the list. Use "none" when you cannot tell.
- bagColor: the main colour of the bag. One of: ${allowed.bagColor.join(", ")}. "clear" is see-through, "white" is opaque white. Use "none" when there is no bag.
- bikeBrand: one of: ${allowed.bikeBrand.join(", ")}. Use "none" when you cannot tell.
- saddleFacing: the way the front of the bike (the nose of the saddle) points in the photo: "left" or "right". Use "none" when the bike faces the camera or you cannot tell.
- bagOnSaddle: true when the bag covers the saddle, false when it lies on the ground, hangs elsewhere, or there is no bag.
- bagBox: [x, y, width, height] around the bag only (not the bike), as fractions of the photo width and height, from the top-left corner. Be tight. null when there is no bag.

Reply with only a JSON array, one object per photo, in this shape:
[{"file":"<file name>","bagOrigin":"...","bagColor":"...","bikeBrand":"...","saddleFacing":"...","bagOnSaddle":true,"bagBox":[0.1,0.2,0.3,0.25]}]`;
}

function runClaude(dir, files) {
  return new Promise((resolve, reject) => {
    execFile(
      "claude",
      ["-p", promptFor(files), "--model", MODEL, "--allowedTools", "Read", "--output-format", "json"],
      { cwd: dir, maxBuffer: 16 * 1024 * 1024, timeout: 15 * 60 * 1000 },
      (error, stdout) => {
        if (error) return reject(error);
        try {
          const text = JSON.parse(stdout).result ?? "";
          const start = text.indexOf("[");
          const end = text.lastIndexOf("]");
          resolve(JSON.parse(text.slice(start, end + 1)));
        } catch (e) {
          reject(new Error(`unreadable answer: ${e.message}`));
        }
      }
    );
  });
}

function tag(value, field) {
  if (value === "none") return "none";
  return allowed[field].includes(value) ? value : undefined;
}

/** Plate box to source-photo box, through the crop the plate was cut with. */
function toSource(box, crop) {
  if (!Array.isArray(box) || box.length !== 4 || !box.every((n) => Number.isFinite(n))) return undefined;
  let [x, y, w, h] = box;
  x = Math.max(0, x);
  y = Math.max(0, y);
  w = Math.min(w, 1 - x);
  h = Math.min(h, 1 - y);
  if (w <= 0.01 || h <= 0.01) return undefined;
  const r = (n) => Math.round(n * 10000) / 10000;
  return [r(crop.cropX + x * crop.cropWidth), r(crop.cropY + y * crop.cropHeight), r(w * crop.cropWidth), r(h * crop.cropHeight)];
}

async function main() {
  const backup = readJSON(backupPath, null);
  if (!backup) throw new Error(`No library backup at ${backupPath}. Open Dry.app once.`);
  const crops = new Map(backup.specimens.map((s) => [s.id, s]));

  const review = readJSON(reviewPath, { version: 1, tags: {} });
  if (review.version !== 1) throw new Error("reviewed-tags.json has an unknown version.");

  const live = await (await fetch(`${SITE}/api/specimens.json`)).json();
  const todo = live.specimens.filter((s) => {
    const crop = crops.get(s.id);
    return crop && crop.rotationDegrees === 0 && !review.tags[s.id]?.bagBox;
  }).slice(0, limit);

  console.log(`${todo.length} plates to review (${live.specimens.length} published).`);
  if (dryRun || todo.length === 0) return;

  const stamp = new Date().toISOString().slice(0, 10);
  const saved = `${reviewPath}.before-${stamp}`;
  if (fs.existsSync(reviewPath) && !fs.existsSync(saved)) fs.copyFileSync(reviewPath, saved);

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "dry-review-"));
  const batches = [];
  for (let i = 0; i < todo.length; i += BATCH) batches.push(todo.slice(i, i + BATCH));

  let done = 0;
  let failed = 0;
  async function work(batch) {
    const files = [];
    for (const s of batch) {
      const res = await fetch(`${SITE}/media/${s.images.w800}`);
      if (!res.ok) continue;
      const file = `${s.id}.jpg`;
      fs.writeFileSync(path.join(dir, file), Buffer.from(await res.arrayBuffer()));
      files.push(file);
    }
    let answers;
    try {
      answers = await runClaude(dir, files);
    } catch (e) {
      failed += batch.length;
      console.error(`Batch failed: ${e.message}`);
      return;
    }
    for (const a of answers) {
      const id = String(a.file ?? "").replace(/\.jpg$/, "");
      const s = batch.find((p) => p.id === id);
      if (!s) continue;
      const crop = crops.get(id);
      const entry = review.tags[id] ?? {};
      for (const field of Object.keys(allowed)) {
        const value = tag(a[field], field);
        if (entry[field] === undefined && value !== undefined) entry[field] = value;
      }
      if (typeof a.bagOnSaddle === "boolean") entry.bagOnSaddle = a.bagOnSaddle;
      const box = toSource(a.bagBox, crop);
      if (box) {
        entry.bagBox = box;
        entry.boxCapture = crop.heroCaptureId ?? undefined;
      }
      review.tags[id] = entry;
      done += 1;
    }
    writeReview(review);
    console.log(`${done} of ${todo.length} reviewed${failed ? `, ${failed} failed` : ""}`);
  }

  const queue = [...batches];
  await Promise.all(
    Array.from({ length: PARALLEL }, async () => {
      while (queue.length) await work(queue.shift());
    })
  );
  fs.rmSync(dir, { recursive: true, force: true });
  console.log(`Done: ${done} reviewed, ${failed} failed. Quit and open Dry.app to use them.`);
}

main().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
