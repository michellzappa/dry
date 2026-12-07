import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(webRoot, "..");

const sourcePath = path.join(repoRoot, "macos/Sources/DryCore/Resources/amsterdam-buurten.geojson");
const outPath = path.join(webRoot, "data/amsterdam-buurten.json");

function round5(n) {
  return Math.round(n * 1e5) / 1e5;
}

const raw = JSON.parse(fs.readFileSync(sourcePath, "utf8"));
if (!raw || raw.type !== "FeatureCollection" || !Array.isArray(raw.features)) {
  throw new Error("Invalid source GeoJSON FeatureCollection");
}

let minLon = Infinity;
let minLat = Infinity;
let maxLon = -Infinity;
let maxLat = -Infinity;

const features = [];

for (const feature of raw.features) {
  const props = feature.properties || {};
  const geom = feature.geometry || {};
  const rawPolygons =
    geom.type === "Polygon"
      ? [geom.coordinates]
      : geom.type === "MultiPolygon"
        ? geom.coordinates
        : [];

  const polygons = [];
  for (const poly of rawPolygons) {
    if (!Array.isArray(poly) || poly.length === 0) continue;
    const rings = [];
    for (const ring of poly) {
      if (!Array.isArray(ring) || ring.length < 4) continue;
      const pts = [];
      for (const coord of ring) {
        const lon = round5(Number(coord[0]));
        const lat = round5(Number(coord[1]));
        if (!Number.isFinite(lon) || !Number.isFinite(lat)) continue;
        if (lon < minLon) minLon = lon;
        if (lon > maxLon) maxLon = lon;
        if (lat < minLat) minLat = lat;
        if (lat > maxLat) maxLat = lat;
        pts.push([lon, lat]);
      }
      if (pts.length >= 4) rings.push(pts);
    }
    if (rings.length > 0) polygons.push(rings);
  }

  if (polygons.length === 0) continue;
  features.push({
    buurtCode: props.buurtCode || null,
    buurtName: props.buurtName || null,
    wijkCode: props.wijkCode || null,
    wijkName: props.wijkName || null,
    stadsdeelName: props.stadsdeelName || null,
    polygons,
  });
}

const output = {
  bounds: { minLon, minLat, maxLon, maxLat },
  features,
};

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify(output));
console.log(`Synced ${features.length} Amsterdam buurten to ${outPath}`);
