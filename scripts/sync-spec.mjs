import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");

const sourcePath = path.join(repoRoot, "spec/taxonomy.json");
const destPath = path.join(repoRoot, "macos/Sources/DryCore/Resources/taxonomy.json");

const checkOnly = process.argv.includes("--check");

const sourceBytes = fs.readFileSync(sourcePath);
// Ensure source parses cleanly before copying or comparing.
JSON.parse(sourceBytes.toString("utf8"));

if (checkOnly) {
  if (!fs.existsSync(destPath)) {
    console.error(`Missing synced taxonomy file at ${destPath}`);
    process.exit(1);
  }
  const destBytes = fs.readFileSync(destPath);
  if (!sourceBytes.equals(destBytes)) {
    console.error(`Drift detected between ${sourcePath} and ${destPath}. Run: node scripts/sync-spec.mjs`);
    process.exit(1);
  }
  console.log("taxonomy.json is in sync.");
  process.exit(0);
}

fs.mkdirSync(path.dirname(destPath), { recursive: true });
fs.writeFileSync(destPath, sourceBytes);
console.log(`Synced ${sourcePath} -> ${destPath}`);
