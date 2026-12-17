import { labelFor } from "@/lib/format";
import printExclude from "@/lib/print-exclude.json";
import printSizes from "@/lib/print-sizes.json";
import siteCopy from "@/lib/site-copy.json";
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
 * or no bag label joins no family, and so does a plate the Mac marks not
 * grid-ready. Each family is cut into disjoint grids of plates that look
 * alike: the bag at about the same scale, in a similar scene (adr/0017). No
 * plate appears twice in grids of one size. Only full grids count, and a grid
 * whose bags differ too much in scale is not made.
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

/**
 * Photos that look wrong in a grid: no bag on the saddle, a person riding, the
 * bag cut off or blurred. They stay in the archive and join no grid.
 */
const GRID_EXCLUDE = new Set<string>(printExclude);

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

/** The same label for a frozen grid, read from its stored rule. */
export function ruleLabel(rule: IssuedGrid["rule"], taxonomy: TaxonomyCatalog): string {
  const bag = rule.bagOrigin
    ? labelFor(rule.bagOrigin, taxonomy.bagOrigin)
    : `${labelFor(rule.bagColor ?? "", taxonomy.bagColor)} bag`;
  const bike = rule.bikeBrand ? labelFor(rule.bikeBrand, taxonomy.bikeBrand) : "Unlabelled bike";
  return `${bag} · ${bike} · ${rule.saddleFacing === "left" ? "←" : "→"}`;
}

/** Bag scale: the share of the plate the bag fills (adr/0017). */
function scaleOf(s: BundleSpecimen): number | null {
  const v = s.ml?.subjectFrameCoverage;
  return typeof v === "number" && v > 0 ? v : null;
}

/** Bags in one grid stay within this factor of each other in scale. */
export const MAX_SCALE_RATIO = 2.5;

/**
 * How unlike two plates look: the scale step between their bags (log ratio)
 * plus the distance between their scenes on the archive's similarity map.
 */
function lookDistance(a: BundleSpecimen, b: BundleSpecimen, fallback: number): number {
  const sa = scaleOf(a) ?? fallback;
  const sb = scaleOf(b) ?? fallback;
  const scale = Math.abs(Math.log(sa / sb));
  const ax = a.ml?.embeddingX;
  const ay = a.ml?.embeddingY;
  const bx = b.ml?.embeddingX;
  const by = b.ml?.embeddingY;
  const scene =
    ax != null && ay != null && bx != null && by != null ? Math.hypot(ax - bx, ay - by) : 0.25;
  return scale + 0.5 * scene;
}

function median(values: number[]): number {
  if (values.length === 0) return 0.2;
  const sorted = [...values].sort((x, y) => x - y);
  return sorted[Math.floor(sorted.length / 2)];
}

/**
 * Cuts a family into grids of look-alike plates. The sharpest free plate
 * seeds a grid and takes its nearest free neighbours. A seed whose
 * neighbours differ too much in scale is set aside, and the next one tries.
 */
function cutLookAlike(plates: BundleSpecimen[], size: StudioGridSize): BundleSpecimen[][] {
  const fallback = median(plates.map(scaleOf).filter((v): v is number => v != null));
  const free = [...plates].sort(
    (a, b) => studioSharpnessScore(b) - studioSharpnessScore(a) || a.id.localeCompare(b.id)
  );
  const chunks: BundleSpecimen[][] = [];
  const maxStep = Math.log(MAX_SCALE_RATIO);
  let seedIndex = 0;
  while (free.length - seedIndex >= size) {
    const seed = free[seedIndex];
    const others = free
      .filter((p) => p !== seed)
      .map((p) => ({ p, d: lookDistance(seed, p, fallback) }))
      .sort((x, y) => x.d - y.d || x.p.id.localeCompare(y.p.id))
      .slice(0, size - 1)
      .map((x) => x.p);
    const chunk = [seed, ...others];
    const scales = chunk.map((p) => scaleOf(p) ?? fallback);
    if (Math.log(Math.max(...scales) / Math.min(...scales)) > maxStep) {
      seedIndex += 1;
      continue;
    }
    chunks.push(chunk);
    for (const p of chunk) free.splice(free.indexOf(p), 1);
    seedIndex = 0;
  }
  return chunks;
}

function meanSharpness(plates: BundleSpecimen[]): number {
  let total = 0;
  for (const p of plates) total += studioSharpnessScore(p);
  return total / plates.length;
}

export function buildStudioGrids(
  specimens: BundleSpecimen[],
  size: StudioGridSize,
  taxonomy: TaxonomyCatalog
): StudioGrid[] {
  const families = new Map<string, Family>();
  for (const s of specimens) {
    if (s.framing.belowResolutionFloor || GRID_EXCLUDE.has(s.id)) continue;
    if (s.ml?.gridReady === false) continue;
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
    const chunks = cutLookAlike(f.plates, size);
    const familyGrids = chunks.length;
    if (familyGrids === 0) continue;
    // Rank 1 is the sharpest grid on average.
    chunks.sort((a, b) => meanSharpness(b) - meanSharpness(a));
    chunks.forEach((chunk, i) => {
      // Hue order inside one grid keeps neighbouring plates calm.
      const plates = [...chunk].sort(
        (a, b) =>
          hexHueSort(a.ml?.dominantColorHex) - hexHueSort(b.ml?.dominantColorHex)
      );
      grids.push({
        id: `${size}:${f.key}#${i + 1}`,
        size,
        familyKey: f.key,
        label: f.label,
        rank: i + 1,
        familyGrids,
        plates,
        filter: f.filter,
      });
    });
  }
  return grids;
}

/** A grid frozen by the Worker (adr/0009). */
export interface IssuedGrid {
  id: string;
  number: number;
  size: StudioGridSize;
  plateIds: string[];
  issuedAt: string;
  rule: Partial<StudioFilterState>;
  /** True once the grid is released as a print (the one-of-one). */
  print?: boolean;
  printedAt?: string;
  priceEur?: number;
  sold?: boolean;
  /** Short print code, given at release: dry.amsterdam/p/<code> (adr/0015). */
  code?: string | null;
  url: string;
}

/**
 * Photo budget (docs/08-editions.md): a plate appears in at most one print
 * of each size. Plates already in a print of this size.
 */
export function printedPlateIds(issued: IssuedGrid[], size: StudioGridSize): Set<string> {
  const used = new Set<string>();
  for (const g of issued) {
    if (g.print === true && g.size === size) for (const id of g.plateIds) used.add(id);
  }
  return used;
}

/** Grids that can still become a print: cut from plates not yet in a print of this size. */
export function buildPrintableGrids(
  specimens: BundleSpecimen[],
  size: StudioGridSize,
  taxonomy: TaxonomyCatalog,
  issued: IssuedGrid[]
): StudioGrid[] {
  const used = printedPlateIds(issued, size);
  const free = used.size === 0 ? specimens : specimens.filter((s) => !used.has(s.id));
  return buildStudioGrids(free, size, taxonomy);
}

export function printCount(issued: IssuedGrid[], size: StudioGridSize): number {
  return issued.filter((g) => g.print === true && g.size === size).length;
}

export function gridPlateKey(plateIds: string[]): string {
  return [...plateIds].sort().join(",");
}

export function formatGridNumber(n: number): string {
  return `Grid No. ${String(n).padStart(3, "0")}`;
}

/**
 * A QR target with a waitlist source tag (?src=card, ?src=print). The Worker
 * keeps the first tag a visitor arrives with and stores it with a signup.
 */
export function taggedUrl(url: string, src: string): string {
  const u = new URL(url);
  if (src) u.searchParams.set("src", src);
  return u.toString();
}

/** Lowercase letters, digits and dashes, as the Worker accepts them. */
export function cleanSourceTag(value: string): string {
  return value
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, "-")
    .replace(/^-+/, "")
    .slice(0, 40);
}

/** dry.amsterdam/grid/<id>, without the scheme, for print. */
export function shortGridUrl(url: string): string {
  return url.replace(/^https?:\/\//, "");
}

export async function fetchIssuedGrids(): Promise<IssuedGrid[]> {
  const resp = await fetch("/api/grids.json", { cache: "no-store" });
  if (!resp.ok) return [];
  const json = (await resp.json().catch(() => null)) as { grids?: IssuedGrid[] } | null;
  return Array.isArray(json?.grids) ? json.grids : [];
}

export async function setPrintSold(id: string, sold: boolean): Promise<IssuedGrid> {
  const resp = await fetch("/api/grids/sold", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ id, sold }),
  });
  const json = (await resp.json().catch(() => null)) as { grid?: IssuedGrid; error?: string } | null;
  if (!resp.ok || !json?.grid) throw new Error(json?.error || `Sold returned HTTP ${resp.status}`);
  return json.grid;
}

export interface PrintAsk {
  grid: number;
  email: string;
  createdAt: string;
}

export async function fetchPrintAsks(): Promise<PrintAsk[]> {
  const resp = await fetch("/api/grids/asks", { cache: "no-store" });
  if (!resp.ok) throw new Error(`Asks returned HTTP ${resp.status}`);
  const json = (await resp.json()) as { asks?: PrintAsk[] };
  return json.asks ?? [];
}

export async function issueStudioGrid(
  grid: StudioGrid,
  shareImage: string,
  options: { print?: boolean } = {}
): Promise<IssuedGrid> {
  const resp = await fetch("/api/grids/issue", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      size: grid.size,
      rule: grid.filter,
      plateIds: grid.plates.map((p) => p.id),
      shareImage,
      ...(options.print ? { print: true } : {}),
    }),
  });
  const json = (await resp.json().catch(() => null)) as {
    ok?: boolean;
    grid?: IssuedGrid;
    error?: string;
  } | null;
  if (!resp.ok || !json?.ok || !json.grid) {
    throw new Error(json?.error || `Issue returned HTTP ${resp.status}`);
  }
  return json.grid;
}

/** Replaces the caption's closing link line with the grid number and URL. */
export function captionWithGrid(caption: string, issued: IssuedGrid): string {
  const identity = `${formatGridNumber(issued.number)} · ${issued.issuedAt}\n${shortGridUrl(issued.url)}`;
  const lines = caption.trimEnd().split("\n");
  if (lines.length > 0 && lines[lines.length - 1].startsWith("dry.amsterdam")) {
    lines.pop();
  }
  return `${lines.join("\n").trimEnd()}\n\n${identity}`;
}

/**
 * Print size per grid size. A 4×4 hangs larger so each photo stays about
 * the same physical size. dpi drops with size so a cell stays close to the
 * 2100 px master width.
 */
export const PRINT_SIZES: Record<StudioGridSize, { wCm: number; hCm: number; dpi: number }> = printSizes;

export function printPixels(size: StudioGridSize): { w: number; h: number } {
  const p = PRINT_SIZES[size];
  return {
    w: Math.round((p.wCm / 2.54) * p.dpi),
    h: Math.round((p.hCm / 2.54) * p.dpi),
  };
}

/** "2024-05 to 2026-11", from the plates' capture months. */
export function captureSpan(plates: BundleSpecimen[]): string | null {
  const months = plates
    .map((p) => p.capturedAt.slice(0, 7))
    .filter((m) => m.length === 7)
    .sort();
  if (months.length === 0) return null;
  const first = months[0];
  const last = months[months.length - 1];
  return first === last ? first : `${first} to ${last}`;
}

/**
 * What a print carries on paper, under the grid: the artist's name bottom
 * left, its short address and a QR code to it bottom right (adr/0013 to
 * adr/0016). Nothing else.
 */
export interface PrintMeta {
  /** The artist's name, bottom left (adr/0016). */
  name: string;
  /** dry.amsterdam/p/<code>, or null before release. */
  label: string | null;
  qrUrl: string | null;
}

/** dry.amsterdam/p/<code> for a released print. */
export function printCodeUrl(issued: IssuedGrid): string | null {
  if (!issued.code) return null;
  return `${new URL(issued.url).origin}/p/${issued.code}`;
}

export function printMetaFor(issued: IssuedGrid | null): PrintMeta {
  const url = issued ? printCodeUrl(issued) : null;
  return {
    name: siteCopy.authorName,
    label: url ? shortGridUrl(url) : null,
    qrUrl: url ? taggedUrl(url, "print") : null,
  };
}

/**
 * A lab test: same geometry as a print, with the Prints page as its address.
 * A test file issues and spends nothing (adr/0010).
 */
export function testPrintMeta(siteUrl: string): PrintMeta {
  const url = `${siteUrl}/prints`;
  return { name: siteCopy.authorName, label: shortGridUrl(url), qrUrl: taggedUrl(url, "test") };
}

/**
 * Footer proportions as a share of print width, shared by the canvas export
 * and the on-screen previews.
 */
export const PRINT_FOOTER = {
  /** QR code side. */
  height: 64 / 1080,
  code: 13 / 1080,
  gapAboveGrid: 22 / 1080,
};

/**
 * Print geometry as shares of print width (height is 1.25). The canvas
 * export and the on-screen posters both read it, so they match.
 */
export function printLayout(cols: number) {
  const pad = 72 / 1080;
  const gap = (cols === 2 ? 16 : cols === 3 ? 12 : 10) / 1080;
  const H = 1.25;
  const availW = 1 - pad * 2;
  const availH = H - pad * 2 - PRINT_FOOTER.height - PRINT_FOOTER.gapAboveGrid;
  let cellW = (availW - gap * (cols - 1)) / cols;
  const fullH = cellW * 1.25 * cols + gap * (cols - 1);
  if (fullH > availH) cellW *= availH / fullH;
  const gridW = cellW * cols + gap * (cols - 1);
  const gridH = cellW * 1.25 * cols + gap * (cols - 1);
  const blockH = gridH + PRINT_FOOTER.gapAboveGrid + PRINT_FOOTER.height;
  const top = pad + (H - pad * 2 - blockH) / 2;
  return {
    gap,
    cellW,
    cellH: cellW * 1.25,
    gridW,
    gridH,
    left: (1 - gridW) / 2,
    top,
    footerTop: top + gridH + PRINT_FOOTER.gapAboveGrid,
  };
}
