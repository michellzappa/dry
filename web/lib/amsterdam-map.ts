import fs from "node:fs";
import path from "node:path";
import {
  MAP_HEIGHT,
  MAP_WIDTH,
  type MapBounds,
  type ProjectedBuurtFeature,
  projectCoordinate,
} from "./geo-projection";

export {
  MAP_HEIGHT,
  MAP_WIDTH,
  projectCoordinate,
  type MapBounds,
  type ProjectedBuurtFeature,
};

interface RawGeoFile {
  bounds: MapBounds;
  features: Array<{
    buurtCode: string | null;
    buurtName: string | null;
    wijkCode: string | null;
    wijkName: string | null;
    stadsdeelName: string | null;
    polygons: number[][][][];
  }>;
}

export interface AmsterdamMapProjection {
  width: number;
  height: number;
  bounds: MapBounds;
  features: ProjectedBuurtFeature[];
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
