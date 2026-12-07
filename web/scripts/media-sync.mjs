import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(webRoot, "..");

const args = process.argv.slice(2);
const dryRun = args.includes("--dry-run");
const dirArg = args.find((arg) => !arg.startsWith("--"));

const bundleDir = dirArg
  ? path.resolve(dirArg)
  : path.join(repoRoot, "exports/web-bundle");
const imagesRoot = path.join(bundleDir, "images");
const bucket = process.env.DRY_R2_BUCKET || "dry-media";

if (!fs.existsSync(imagesRoot)) {
  console.error(`No images folder found at ${imagesRoot}`);
  process.exit(1);
}

function walkFiles(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkFiles(full));
    } else if (entry.isFile() && /\.(jpe?g|png|webp)$/i.test(entry.name)) {
      out.push(full);
    }
  }
  return out.sort();
}

const files = walkFiles(imagesRoot);
console.log(`Found ${files.length} image files in ${imagesRoot} (bucket: ${bucket})`);

for (const filePath of files) {
  const rel = path.relative(bundleDir, filePath).split(path.sep).join("/");
  const ext = path.extname(filePath).toLowerCase();
  const contentType = ext === ".png" ? "image/png" : ext === ".webp" ? "image/webp" : "image/jpeg";

  if (dryRun) {
    console.log(`[dry-run] wrangler r2 object put ${bucket}/${rel} --file ${filePath} --content-type ${contentType} --remote`);
    continue;
  }

  const res = spawnSync(
    "pnpm",
    [
      "exec",
      "wrangler",
      "r2",
      "object",
      "put",
      `${bucket}/${rel}`,
      "--file",
      filePath,
      "--content-type",
      contentType,
      "--remote",
    ],
    { cwd: webRoot, stdio: "inherit" }
  );
  if (res.status !== 0) {
    process.exit(res.status ?? 1);
  }
}

console.log(dryRun ? "Dry run complete." : `Uploaded ${files.length} files to R2 bucket ${bucket}.`);
