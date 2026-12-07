import fs from "node:fs";
import path from "node:path";
import {
  type ArchiveStats,
  type CountEntry,
  computeArchiveStats,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTagWithSource,
  formatTaxonomySummary,
  labelFor,
  mediaUrlFor as formatMediaUrl,
  publicSpecimenKey,
  sortSpecimensNewest,
} from "./format";
import {
  type TaxonomyCatalog,
  TaxonomyCatalogSchema,
  type WebBundle,
  WebBundleSchema,
} from "./schema";

export {
  computeArchiveStats,
  formatNeighborhood,
  formatSpecimenAlt,
  formatTagWithSource,
  formatTaxonomySummary,
  labelFor,
  publicSpecimenKey,
  sortSpecimensNewest,
  type ArchiveStats,
  type CountEntry,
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
