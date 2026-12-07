import fs from "node:fs";
import path from "node:path";
import {
  type BundleSpecimen,
  type TaxonomyCatalog,
  TaxonomyCatalogSchema,
  type TaxonomyOption,
  type WebBundle,
  WebBundleSchema,
} from "./schema";

export interface CountEntry {
  key: string;
  label: string;
  count: number;
}

export interface ArchiveStats {
  totalSpecimens: number;
  buurtCount: number;
  wijkCount: number;
  byBagOrigin: CountEntry[];
  byBikeBrand: CountEntry[];
  byCameraProfile: CountEntry[];
  byWijk: CountEntry[];
}

export function loadBundle(): WebBundle {
  const filePath = path.join(process.cwd(), "data/specimens.json");
  const raw = JSON.parse(fs.readFileSync(filePath, "utf8"));
  return WebBundleSchema.parse(raw);
}

export function loadTaxonomy(): TaxonomyCatalog {
  const filePath = path.join(process.cwd(), "data/taxonomy.json");
  const raw = JSON.parse(fs.readFileSync(filePath, "utf8"));
  return TaxonomyCatalogSchema.parse(raw);
}

export function labelFor(
  value: string | null | undefined,
  options: TaxonomyOption[]
): string {
  if (!value) return "Unknown";
  const match = options.find(
    (opt) => opt.id.toLowerCase() === value.toLowerCase()
  );
  return match ? match.label : value;
}

export function mediaUrlFor(relativePath: string): string {
  const base = (process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media").replace(
    /\/+$/,
    ""
  );
  const cleanRel = relativePath.replace(/^\/+/, "");
  return `${base}/${cleanRel}`;
}

export function formatNeighborhood(specimen: BundleSpecimen): string {
  if (specimen.location.outsideAmsterdam) {
    return specimen.location.buurtName || "Outside Amsterdam";
  }
  const parts = [specimen.location.wijkName, specimen.location.buurtName].filter(
    (part): part is string => Boolean(part && part.trim().length > 0)
  );
  if (parts.length === 2 && parts[0] === parts[1]) {
    return parts[0];
  }
  if (parts.length > 0) {
    return parts.join(" / ");
  }
  return specimen.location.stadsdeelName || "Amsterdam";
}

function aggregateCounts(
  values: Array<string | null | undefined>,
  options: TaxonomyOption[] = []
): CountEntry[] {
  const counts = new Map<string, number>();
  for (const val of values) {
    if (!val) continue;
    counts.set(val, (counts.get(val) || 0) + 1);
  }
  return Array.from(counts.entries())
    .map(([key, count]) => ({
      key,
      label: labelFor(key, options),
      count,
    }))
    .sort((a, b) =>
      b.count !== a.count ? b.count - a.count : a.label.localeCompare(b.label)
    );
}

export function computeArchiveStats(
  specimens: BundleSpecimen[],
  taxonomy: TaxonomyCatalog
): ArchiveStats {
  const buurts = new Set(
    specimens.map((s) => s.location.buurtName).filter(Boolean)
  );
  const wijks = new Set(
    specimens.map((s) => s.location.wijkName).filter(Boolean)
  );

  return {
    totalSpecimens: specimens.length,
    buurtCount: buurts.size,
    wijkCount: wijks.size,
    byBagOrigin: aggregateCounts(
      specimens.map((s) => s.taxonomy.bagOrigin),
      taxonomy.bagOrigin
    ),
    byBikeBrand: aggregateCounts(
      specimens.map((s) => s.taxonomy.bikeBrand),
      taxonomy.bikeBrand
    ),
    byCameraProfile: aggregateCounts(
      specimens.map((s) => s.camera.profile),
      taxonomy.cameraProfile
    ),
    byWijk: aggregateCounts(specimens.map((s) => s.location.wijkName)),
  };
}
