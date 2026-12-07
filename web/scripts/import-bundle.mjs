import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { validateBundleFile } from "./validate-bundle.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(webRoot, "..");

const sourceDir = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(repoRoot, "exports/web-bundle");

const sourceManifest = path.join(sourceDir, "specimens.json");
const sourceImages = path.join(sourceDir, "images");

if (!fs.existsSync(sourceManifest)) {
  console.error(`Missing specimens.json in bundle directory: ${sourceDir}`);
  process.exit(1);
}

const bundle = validateBundleFile(sourceManifest);

const destManifest = path.join(webRoot, "data/specimens.json");
const destMediaImages = path.join(webRoot, "public/media/images");

fs.copyFileSync(sourceManifest, destManifest);

fs.rmSync(destMediaImages, { recursive: true, force: true });
if (fs.existsSync(sourceImages)) {
  fs.mkdirSync(path.dirname(destMediaImages), { recursive: true });
  fs.cpSync(sourceImages, destMediaImages, { recursive: true });
}

console.log(`Imported ${bundle.specimens.length} specimens into ${destManifest}`);
if (fs.existsSync(sourceImages)) {
  console.log(`Copied local preview images to ${destMediaImages}`);
}
