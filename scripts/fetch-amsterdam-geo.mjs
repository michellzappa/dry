import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const outPath = path.join(
  repoRoot,
  "macos/Sources/DryCore/Resources/amsterdam-buurten.geojson"
);

const LAYERS = {
  buurt:
    "https://maps.amsterdam.nl/open_geodata/geojson_lnglat.php?KAARTLAAG=INDELING_BUURT&THEMA=gebiedsindeling",
  wijk:
    "https://maps.amsterdam.nl/open_geodata/geojson_lnglat.php?KAARTLAAG=INDELING_WIJK&THEMA=gebiedsindeling",
  stadsdeel:
    "https://maps.amsterdam.nl/open_geodata/geojson_lnglat.php?KAARTLAAG=INDELING_STADSDEEL&THEMA=gebiedsindeling",
};

const LON_MIN = 4.70;
const LON_MAX = 5.15;
const LAT_MIN = 52.25;
const LAT_MAX = 52.46;

function pickProp(props, candidates) {
  if (!props || typeof props !== "object") return null;
  const keys = Object.keys(props);
  for (const name of candidates) {
    if (props[name] != null && String(props[name]).trim() !== "") {
      return String(props[name]).trim();
    }
    const lower = name.toLowerCase();
    const matchKey = keys.find((k) => k.toLowerCase() === lower);
    if (matchKey && props[matchKey] != null && String(props[matchKey]).trim() !== "") {
      return String(props[matchKey]).trim();
    }
  }
  return null;
}

function roundCoord(n) {
  return Math.round(n * 1e6) / 1e6;
}

function normalizeRings(rings) {
  const cleaned = [];
  for (const ring of rings) {
    if (!Array.isArray(ring) || ring.length < 4) continue;
    const pts = [];
    for (const coord of ring) {
      if (!Array.isArray(coord) || coord.length < 2) continue;
      const lon = Number(coord[0]);
      const lat = Number(coord[1]);
      if (!Number.isFinite(lon) || !Number.isFinite(lat)) continue;
      if (lon < LON_MIN || lon > LON_MAX || lat < LAT_MIN || lat > LAT_MAX) {
        throw new Error(`Coordinate out of Amsterdam WGS84 bounds: [${lon}, ${lat}]`);
      }
      pts.push([roundCoord(lon), roundCoord(lat)]);
    }
    if (pts.length >= 4) {
      cleaned.push(pts);
    }
  }
  return cleaned;
}

function normalizeGeometry(geometry) {
  if (!geometry || !geometry.type || !geometry.coordinates) {
    throw new Error("Feature is missing geometry");
  }
  if (geometry.type === "Polygon") {
    const rings = normalizeRings(geometry.coordinates);
    if (rings.length === 0) throw new Error("Polygon has no valid rings");
    return { type: "Polygon", coordinates: rings };
  }
  if (geometry.type === "MultiPolygon") {
    const polys = [];
    for (const poly of geometry.coordinates) {
      const rings = normalizeRings(poly);
      if (rings.length > 0) polys.push(rings);
    }
    if (polys.length === 0) throw new Error("MultiPolygon has no valid polygons");
    return { type: "MultiPolygon", coordinates: polys };
  }
  throw new Error(`Unsupported geometry type: ${geometry.type}`);
}

function computeBBox(geometry) {
  let minLon = Infinity;
  let minLat = Infinity;
  let maxLon = -Infinity;
  let maxLat = -Infinity;
  const polys =
    geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates;
  for (const poly of polys) {
    for (const ring of poly) {
      for (const [lon, lat] of ring) {
        if (lon < minLon) minLon = lon;
        if (lat < minLat) minLat = lat;
        if (lon > maxLon) maxLon = lon;
        if (lat > maxLat) maxLat = lat;
      }
    }
  }
  return [minLon, minLat, maxLon, maxLat];
}

function pointInRing(lon, lat, ring) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const xi = ring[i][0];
    const yi = ring[i][1];
    const xj = ring[j][0];
    const yj = ring[j][1];
    const intersects =
      yi > lat !== yj > lat &&
      lon < ((xj - xi) * (lat - yi)) / (yj - yi) + xi;
    if (intersects) inside = !inside;
  }
  return inside;
}

function pointInPolygon(lon, lat, rings) {
  if (rings.length === 0 || !pointInRing(lon, lat, rings[0])) return false;
  for (let i = 1; i < rings.length; i++) {
    if (pointInRing(lon, lat, rings[i])) return false;
  }
  return true;
}

function pointInGeometry(lon, lat, geometry) {
  if (geometry.type === "Polygon") {
    return pointInPolygon(lon, lat, geometry.coordinates);
  }
  for (const poly of geometry.coordinates) {
    if (pointInPolygon(lon, lat, poly)) return true;
  }
  return false;
}

function findInteriorPoint(geometry) {
  const polys =
    geometry.type === "Polygon" ? [geometry.coordinates] : geometry.coordinates;
  const firstOuter = polys[0][0];
  let sumLon = 0;
  let sumLat = 0;
  for (const [lon, lat] of firstOuter) {
    sumLon += lon;
    sumLat += lat;
  }
  const avgLon = sumLon / firstOuter.length;
  const avgLat = sumLat / firstOuter.length;
  if (pointInGeometry(avgLon, avgLat, geometry)) {
    return [avgLon, avgLat];
  }

  // Fallback for concave rings: scan horizontal midpoint of intersections.
  const bbox = computeBBox(geometry);
  for (let step = 1; step <= 9; step++) {
    const lat = bbox[1] + ((bbox[3] - bbox[1]) * step) / 10;
    const xs = [];
    for (const poly of polys) {
      const ring = poly[0];
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        const yi = ring[i][1];
        const yj = ring[j][1];
        if (yi > lat !== yj > lat) {
          const x =
            ((ring[j][0] - ring[i][0]) * (lat - yi)) / (yj - yi) + ring[i][0];
          xs.push(x);
        }
      }
    }
    xs.sort((a, b) => a - b);
    for (let i = 0; i + 1 < xs.length; i += 2) {
      const midLon = (xs[i] + xs[i + 1]) / 2;
      if (pointInGeometry(midLon, lat, geometry)) {
        return [midLon, lat];
      }
    }
  }
  return [firstOuter[0][0], firstOuter[0][1]];
}

async function fetchGeoJSON(name, url) {
  const res = await fetch(url);
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} fetching ${name} from ${url}`);
  }
  const data = await res.json();
  if (!data || data.type !== "FeatureCollection" || !Array.isArray(data.features)) {
    throw new Error(`Invalid GeoJSON FeatureCollection for ${name}`);
  }
  if (data.features.length > 0) {
    console.log(`${name} sample props:`, JSON.stringify(data.features[0].properties));
  }
  return data;
}

function indexAdminLayer(collection, codeCandidates, nameCandidates) {
  const items = [];
  const byCode = new Map();
  for (const f of collection.features) {
    const geometry = normalizeGeometry(f.geometry);
    const code = pickProp(f.properties, codeCandidates);
    const name = pickProp(f.properties, nameCandidates);
    const bbox = computeBBox(geometry);
    const entry = { code, name, geometry, bbox };
    items.push(entry);
    if (code) byCode.set(code, entry);
  }
  return { items, byCode };
}

function findContainingAdmin(lon, lat, index) {
  for (const item of index.items) {
    const [minLon, minLat, maxLon, maxLat] = item.bbox;
    if (lon < minLon || lon > maxLon || lat < minLat || lat > maxLat) continue;
    if (pointInGeometry(lon, lat, item.geometry)) {
      return item;
    }
  }
  return null;
}

async function main() {
  const [buurtRaw, wijkRaw, stadsdeelRaw] = await Promise.all([
    fetchGeoJSON("buurt", LAYERS.buurt),
    fetchGeoJSON("wijk", LAYERS.wijk),
    fetchGeoJSON("stadsdeel", LAYERS.stadsdeel),
  ]);

  const wijkIndex = indexAdminLayer(
    wijkRaw,
    ["Wijkcode", "CBS_wijkcode", "Code", "Wijk_code"],
    ["Wijk", "Wijknaam", "Naam", "Label"]
  );
  const stadsdeelIndex = indexAdminLayer(
    stadsdeelRaw,
    ["Stadsdeelcode", "Stadsdeel_code", "Code"],
    ["Stadsdeel", "Stadsdeelnaam", "Naam", "Label"]
  );

  const normalizedFeatures = [];
  for (const f of buurtRaw.features) {
    const geometry = normalizeGeometry(f.geometry);
    const props = f.properties || {};

    const buurtCode = pickProp(props, ["Buurtcode", "CBS_buurtcode", "Code", "Buurt_code"]);
    const buurtName = pickProp(props, ["Buurt", "Buurtnaam", "Naam", "Label"]);

    let wijkCode = pickProp(props, ["Wijkcode", "CBS_wijkcode", "Wijk_code"]);
    let wijkName = pickProp(props, ["Wijk", "Wijknaam"]);
    let stadsdeelCode = pickProp(props, ["Stadsdeelcode", "Stadsdeel_code"]);
    let stadsdeelName = pickProp(props, ["Stadsdeel", "Stadsdeelnaam"]);

    if (!wijkCode && buurtCode && buurtCode.length >= 2) {
      const candidates = [buurtCode.slice(0, 3), buurtCode.slice(0, 4), buurtCode.slice(0, 2)];
      for (const cand of candidates) {
        if (wijkIndex.byCode.has(cand)) {
          wijkCode = cand;
          break;
        }
      }
    }
    if (wijkCode && !wijkName && wijkIndex.byCode.has(wijkCode)) {
      wijkName = wijkIndex.byCode.get(wijkCode).name;
    }

    if (!stadsdeelCode && buurtCode && stadsdeelIndex.byCode.has(buurtCode.slice(0, 1))) {
      stadsdeelCode = buurtCode.slice(0, 1);
    }
    if (stadsdeelCode && !stadsdeelName && stadsdeelIndex.byCode.has(stadsdeelCode)) {
      stadsdeelName = stadsdeelIndex.byCode.get(stadsdeelCode).name;
    }

    if (!wijkName || !stadsdeelName) {
      const [probeLon, probeLat] = findInteriorPoint(geometry);
      if (!wijkName) {
        const wijkMatch = findContainingAdmin(probeLon, probeLat, wijkIndex);
        if (wijkMatch) {
          wijkCode = wijkCode || wijkMatch.code;
          wijkName = wijkMatch.name;
        }
      }
      if (!stadsdeelName) {
        const sdMatch = findContainingAdmin(probeLon, probeLat, stadsdeelIndex);
        if (sdMatch) {
          stadsdeelCode = stadsdeelCode || sdMatch.code;
          stadsdeelName = sdMatch.name;
        }
      }
    }

    if (!buurtCode || !buurtName) {
      throw new Error(`Missing buurtCode or buurtName in properties: ${JSON.stringify(props)}`);
    }

    normalizedFeatures.push({
      type: "Feature",
      properties: {
        buurtCode,
        buurtName,
        wijkCode: wijkCode || null,
        wijkName: wijkName || null,
        stadsdeelCode: stadsdeelCode || null,
        stadsdeelName: stadsdeelName || null,
      },
      geometry,
    });
  }

  if (normalizedFeatures.length < 100) {
    throw new Error(`Expected >= 100 Amsterdam buurten, got ${normalizedFeatures.length}`);
  }

  const output = {
    type: "FeatureCollection",
    features: normalizedFeatures,
  };

  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, JSON.stringify(output));

  const bytes = fs.statSync(outPath).size;
  console.log(`Wrote ${normalizedFeatures.length} buurten to ${outPath} (${bytes} bytes)`);

  // Self-check against real coordinate from BikeBags screenshot: (52.356962, 4.888580)
  const testLon = 4.888580;
  const testLat = 52.356962;
  const matched = normalizedFeatures.find((f) => pointInGeometry(testLon, testLat, f.geometry));
  console.log("Self-check (52.356962, 4.888580):", matched ? JSON.stringify(matched.properties) : "NO MATCH");
  if (!matched) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
