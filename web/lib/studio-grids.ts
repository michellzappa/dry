import { labelFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import {
  type StudioFilterState,
  hexHueSort,
  studioSharpnessScore,
} from "@/lib/studio-filter";

/**
 * Strict grids for IG posts, postcards and prints.
 *
 * A family is the set of plates that share every rule: saddle facing, bag
 * (store when labelled, else colour) and bike brand. A plate with no facing
 * or no bag label joins no family. Each family is cut into disjoint grids,
 * strongest plates first, so no plate appears twice in grids of one size.
 * Only full grids count.
 */

export type StudioGridSize = 4 | 9 | 16;

export interface StudioGrid {
  id: string;
  size: StudioGridSize;
  familyKey: string;
  label: string;
  /** 1-based position inside its family; 1 holds the strongest plates. */
  rank: number;
  familyGrids: number;
  plates: BundleSpecimen[];
  /** Filter that reproduces the family, for captions and subtitles. */
  filter: Partial<StudioFilterState>;
}

const NON_STORE_ORIGINS = new Set(["other", "unbranded"]);

interface Family {
  key: string;
  label: string;
  filter: Partial<StudioFilterState>;
  plates: BundleSpecimen[];
}

function familyFor(
  s: BundleSpecimen,
  taxonomy: TaxonomyCatalog
): Omit<Family, "plates"> | null {
  const facing = s.taxonomy.saddleFacing;
  if (facing !== "left" && facing !== "right") return null;

  const origin = s.taxonomy.bagOrigin;
  const color = s.taxonomy.bagColor;
  let bagKey: string;
  let bagLabel: string;
  const filter: Partial<StudioFilterState> = { saddleFacing: facing };
  if (origin && !NON_STORE_ORIGINS.has(origin)) {
    bagKey = `origin:${origin}`;
    bagLabel = labelFor(origin, taxonomy.bagOrigin);
    filter.bagOrigin = origin;
  } else if (color) {
    bagKey = `colour:${color}`;
    bagLabel = `${labelFor(color, taxonomy.bagColor)} bag`;
    filter.bagColor = color;
  } else {
    return null;
  }

  const brand = s.taxonomy.bikeBrand;
  const bikeLabel = brand ? labelFor(brand, taxonomy.bikeBrand) : "Unlabelled bike";
  if (brand) filter.bikeBrand = brand;

  return {
    key: `${facing}|${bagKey}|${brand ?? "none"}`,
    label: `${bagLabel} · ${bikeLabel} · ${facing === "left" ? "←" : "→"}`,
    filter,
  };
}

export function buildStudioGrids(
  specimens: BundleSpecimen[],
  size: StudioGridSize,
  taxonomy: TaxonomyCatalog
): StudioGrid[] {
  const families = new Map<string, Family>();
  for (const s of specimens) {
    if (s.framing.belowResolutionFloor) continue;
    const f = familyFor(s, taxonomy);
    if (!f) continue;
    const existing = families.get(f.key);
    if (existing) existing.plates.push(s);
    else families.set(f.key, { ...f, plates: [s] });
  }

  const ordered = [...families.values()]
    .filter((f) => f.plates.length >= size)
    .sort((a, b) => b.plates.length - a.plates.length || a.key.localeCompare(b.key));

  const grids: StudioGrid[] = [];
  for (const f of ordered) {
    const strongest = [...f.plates].sort(
      (a, b) =>
        studioSharpnessScore(b) - studioSharpnessScore(a) ||
        b.capturedAt.localeCompare(a.capturedAt)
    );
    const familyGrids = Math.floor(strongest.length / size);
    for (let rank = 1; rank <= familyGrids; rank += 1) {
      // Hue order inside one grid keeps neighbouring plates calm.
      const plates = strongest
        .slice((rank - 1) * size, rank * size)
        .sort(
          (a, b) =>
            hexHueSort(a.ml?.dominantColorHex) - hexHueSort(b.ml?.dominantColorHex)
        );
      grids.push({
        id: `${size}:${f.key}#${rank}`,
        size,
        familyKey: f.key,
        label: f.label,
        rank,
        familyGrids,
        plates,
        filter: f.filter,
      });
    }
  }
  return grids;
}
