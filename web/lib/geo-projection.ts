export interface MapBounds {
  minLon: number;
  minLat: number;
  maxLon: number;
  maxLat: number;
}

export interface ProjectedBuurtFeature {
  buurtCode: string;
  buurtName: string;
  wijkName: string;
  stadsdeelName: string;
  pathData: string;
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
  bounds: MapBounds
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
