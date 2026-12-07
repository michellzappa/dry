import fs from "node:fs";
import path from "node:path";

interface RawGeoFile {
  bounds: {
    minLon: number;
    minLat: number;
    maxLon: number;
    maxLat: number;
  };
  features: Array<{
    buurtCode: string | null;
    buurtName: string | null;
    wijkCode: string | null;
    wijkName: string | null;
    stadsdeelName: string | null;
    polygons: number[][][][];
  }>;
}

export interface ProjectedBuurtFeature {
  buurtCode: string;
  buurtName: string;
  wijkName: string;
  stadsdeelName: string;
  pathData: string;
}

export interface AmsterdamMapProjection {
  width: number;
  height: number;
  bounds: RawGeoFile["bounds"];
  features: ProjectedBuurtFeature[];
}

export const MAP_WIDTH = 960;
export const MAP_HEIGHT = 760;
const MAP_PADDING = 24;
// Cosine correction at Amsterdam latitude (52.37 N).
const LON_SCALE = Math.cos((52.37 * Math.PI) / 180);

function round1(n: number): number {
  return Math.round(n * 10) / 10;
}

export function projectCoordinate(
  lat: number,
  lon: number,
  bounds: RawGeoFile["bounds"]
): { x: number; y: number } {
  const spanX = Math.max((bounds.maxLon - bounds.minLon) * LON_SCALE, 0.001);
  const spanY = Math.max(bounds.maxLat - bounds.minLat, 0.001);
  const innerW = MAP_WIDTH - MAP_PADDING * 2;
  const innerH = MAP_HEIGHT - MAP_PADDING * 2;
  const scale = Math.min(innerW / spanX, innerH / spanY);

  const drawnW = spanX * scale;
  const drawnH = spanY * scale;
  const offsetX = (MAP_WIDTH - drawnW) / 2;
  const offsetY = (MAP_HEIGHT - drawnH) / 2;

  const x = offsetX + (lon - bounds.minLon) * LON_SCALE * scale;
  const y = offsetY + (bounds.maxLat - lat) * scale;
  return { x: round1(x), y: round1(y) };
}

export function loadAmsterdamMapProjection(): AmsterdamMapProjection {
  const filePath = path.join(process.cwd(), "data/amsterdam-buurten.json");
  const raw = JSON.parse(fs.readFileSync(filePath, "utf8")) as RawGeoFile;

  const features: ProjectedBuurtFeature[] = raw.features.map((f, index) => {
    const segments: string[] = [];
    for (const poly of f.polygons) {
      for (const ring of poly) {
        if (ring.length < 3) continue;
        const cmds = ring.map(([lon, lat], ptIdx) => {
          const { x, y } = projectCoordinate(lat, lon, raw.bounds);
          return `${ptIdx === 0 ? "M" : "L"}${x},${y}`;
        });
        segments.push(`${cmds.join("")}Z`);
      }
    }

    return {
      buurtCode: f.buurtCode || `B-${index}`,
      buurtName: f.buurtName || "Unknown",
      wijkName: f.wijkName || "Unknown",
      stadsdeelName: f.stadsdeelName || "Amsterdam",
      pathData: segments.join(""),
    };
  });

  return {
    width: MAP_WIDTH,
    height: MAP_HEIGHT,
    bounds: raw.bounds,
    features,
  };
}
