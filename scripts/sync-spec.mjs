import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");

const sourcePath = path.join(repoRoot, "spec/taxonomy.json");
const destPaths = [
  path.join(repoRoot, "macos/Sources/DryCore/Resources/taxonomy.json"),
  path.join(repoRoot, "web/data/taxonomy.json"),
];

const checkOnly = process.argv.includes("--check");

const sourceBytes = fs.readFileSync(sourcePath);
// Ensure source parses cleanly before copying or comparing.
JSON.parse(sourceBytes.toString("utf8"));

if (checkOnly) {
  let hasError = false;
  for (const destPath of destPaths) {
    if (!fs.existsSync(destPath)) {
      console.error(`Missing synced taxonomy file at ${destPath}`);
      hasError = true;
      continue;
    }
    const destBytes = fs.readFileSync(destPath);
    if (!sourceBytes.equals(destBytes)) {
      console.error(`Drift detected between ${sourcePath} and ${destPath}. Run: node scripts/sync-spec.mjs`);
      hasError = true;
    }
  }
  if (hasError) process.exit(1);
  console.log("taxonomy.json is in sync across macos and web.");
  process.exit(0);
}

for (const destPath of destPaths) {
  fs.mkdirSync(path.dirname(destPath), { recursive: true });
  fs.writeFileSync(destPath, sourceBytes);
  console.log(`Synced ${sourcePath} -> ${destPath}`);
}
