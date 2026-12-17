/**
 * Which photos may join a grid, and what the photos of one grid share
 * (docs/08-editions.md). Studio builds grids with these rules and the Worker
 * checks new ones against them, so they live here only. No `@/` imports: the
 * Worker bundles this file too.
 *
 * Issued grids are frozen (adr/0009). A rule added later never applies to
 * them.
 */
import printExclude from "./print-exclude.json" with { type: "json" };

/**
 * Photos that look wrong in a grid: no bag on the saddle, a person riding, the
 * bag cut off or blurred. They stay in the archive and join no grid.
 */
const EXCLUDED = new Set<string>(printExclude);

/** Bag labels that name no shop, so the bag colour decides instead. */
const NON_STORE_ORIGINS = new Set(["other", "unbranded"]);

/** A photo is a night shot when the sun was further than this below the horizon. */
export const NIGHT_SUN_ALTITUDE_DEG = -4;

/** The archive is one city, so one point is close enough for the sun. */
const AMSTERDAM = { latitude: 52.37, longitude: 4.89 };

/** Height of the sun over Amsterdam in degrees (low-precision solar position). */
export function sunAltitude(at: Date): number {
  const rad = Math.PI / 180;
  const days = at.getTime() / 86_400_000 - 10_957.5; // days since 2000-01-01 12:00 UTC
  const meanLongitude = 280.46 + 0.9856474 * days;
  const anomaly = (357.528 + 0.9856003 * days) * rad;
  const ecliptic = (meanLongitude + 1.915 * Math.sin(anomaly) + 0.02 * Math.sin(2 * anomaly)) * rad;
  const obliquity = (23.439 - 0.0000004 * days) * rad;
  const rightAscension = Math.atan2(Math.cos(obliquity) * Math.sin(ecliptic), Math.cos(ecliptic));
  const declination = Math.asin(Math.sin(obliquity) * Math.sin(ecliptic));
  const siderealHours = 18.697374558 + 24.06570982441908 * days;
  const hourAngle = (siderealHours * 15 + AMSTERDAM.longitude) * rad - rightAscension;
  const latitude = AMSTERDAM.latitude * rad;
  const sine =
    Math.sin(latitude) * Math.sin(declination) +
    Math.cos(latitude) * Math.cos(declination) * Math.cos(hourAngle);
  return Math.asin(sine) / rad;
}

export function isNightShot(capturedAt: string): boolean {
  const at = new Date(capturedAt);
  return !Number.isNaN(at.getTime()) && sunAltitude(at) < NIGHT_SUN_ALTITUDE_DEG;
}

export interface GridPhoto {
  id: string;
  capturedAt: string;
  framing?: { belowResolutionFloor?: boolean };
  ml?: { gridReady?: boolean | null } | null;
  taxonomy?: {
    saddleFacing?: string | null;
    bagOrigin?: string | null;
    bagColor?: string | null;
    bikeBrand?: string | null;
  };
}

/** What the photos of one grid share. Exactly one of the two bag keys is set. */
export interface FamilyRule {
  saddleFacing: "left" | "right";
  bagOrigin?: string;
  bagColor?: string;
  bikeBrand?: string;
}

/**
 * Whether a photo may join any grid: it looks right, it prints sharp, its
 * tags are checked (adr/0017) and it was not taken at night (adr/0018).
 */
export function joinsGrids(photo: GridPhoto): boolean {
  if (EXCLUDED.has(photo.id)) return false;
  if (photo.framing?.belowResolutionFloor) return false;
  if (photo.ml?.gridReady === false) return false;
  return !isNightShot(photo.capturedAt);
}

/** The family a photo belongs to: saddle facing, bag (shop, else colour) and bike brand. */
export function familyRule(photo: GridPhoto): FamilyRule | null {
  const tags = photo.taxonomy ?? {};
  const facing = tags.saddleFacing;
  if (facing !== "left" && facing !== "right") return null;
  const rule: FamilyRule = { saddleFacing: facing };
  if (tags.bagOrigin && !NON_STORE_ORIGINS.has(tags.bagOrigin)) rule.bagOrigin = tags.bagOrigin;
  else if (tags.bagColor) rule.bagColor = tags.bagColor;
  else return null;
  if (tags.bikeBrand) rule.bikeBrand = tags.bikeBrand;
  return rule;
}

/** Whether a photo may be in a new grid with this rule. */
export function matchesRule(photo: GridPhoto, rule: Partial<FamilyRule>): boolean {
  if (!joinsGrids(photo)) return false;
  const own = familyRule(photo);
  return (
    own !== null &&
    own.saddleFacing === rule.saddleFacing &&
    (own.bagOrigin ?? null) === (rule.bagOrigin ?? null) &&
    (own.bagColor ?? null) === (rule.bagColor ?? null) &&
    (own.bikeBrand ?? null) === (rule.bikeBrand ?? null)
  );
}
