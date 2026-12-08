import fs from "node:fs";
import path from "node:path";
import {
  type ArchiveStats,
  BIKE_STATE_FALLBACK_OPTIONS,
  type CountEntry,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  type TimeOfDayBucket,
  computeArchiveStats,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTagWithSource,
  formatTaxonomySummary,
  labelFor,
  mediaUrlFor as formatMediaUrl,
  publicSpecimenKey,
  sortSpecimensNewest,
  timeOfDayFor,
} from "./format";
import {
  type TaxonomyCatalog,
  TaxonomyCatalogSchema,
  type WebBundle,
  WebBundleSchema,
} from "./schema";

export {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  computeArchiveStats,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTagWithSource,
  formatTaxonomySummary,
  labelFor,
  publicSpecimenKey,
  sortSpecimensNewest,
  timeOfDayFor,
  type ArchiveStats,
  type CountEntry,
  type TimeOfDayBucket,
};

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

export function mediaUrlFor(relativePath: string): string {
  return formatMediaUrl(
    relativePath,
    process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media"
  );
}
