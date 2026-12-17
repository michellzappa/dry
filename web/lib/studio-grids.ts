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
 * or no bag label joins no family. Each family is cut into disjoint grids of
 * similar subject coverage, so no plate appears twice in grids of one size
 * and the saddle sits at one scale across a grid. Only full grids count.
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

/** The same label for a frozen grid, read from its stored rule. */
export function ruleLabel(rule: IssuedGrid["rule"], taxonomy: TaxonomyCatalog): string {
  const bag = rule.bagOrigin
    ? labelFor(rule.bagOrigin, taxonomy.bagOrigin)
    : `${labelFor(rule.bagColor ?? "", taxonomy.bagColor)} bag`;
  const bike = rule.bikeBrand ? labelFor(rule.bikeBrand, taxonomy.bikeBrand) : "Unlabelled bike";
  return `${bag} · ${bike} · ${rule.saddleFacing === "left" ? "←" : "→"}`;
}

function coverageOf(s: BundleSpecimen): number {
  return s.ml?.subjectFrameCoverage ?? 0.6;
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
    // Group by subject coverage so every cell shows the saddle at about the
    // same scale. The leftover plates are the coverage extremes on both ends.
    const byCoverage = [...f.plates].sort(
      (a, b) =>
        coverageOf(a) - coverageOf(b) ||
        studioSharpnessScore(b) - studioSharpnessScore(a)
    );
    const familyGrids = Math.floor(byCoverage.length / size);
    const skip = Math.floor((byCoverage.length - familyGrids * size) / 2);
    const chunks: BundleSpecimen[][] = [];
    for (let i = 0; i < familyGrids; i += 1) {
      const start = skip + i * size;
      chunks.push(byCoverage.slice(start, start + size));
    }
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
export const PRINT_SIZES: Record<StudioGridSize, { wCm: number; hCm: number; dpi: number }> = {
  4: { wCm: 40, hCm: 50, dpi: 300 },
  9: { wCm: 60, hCm: 75, dpi: 240 },
  16: { wCm: 80, hCm: 100, dpi: 200 },
};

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

/** What a print carries on paper, under the grid. */
export interface PrintMeta {
  title: string;
  lines: string[];
  /** Short grid URL, or null before the grid is issued. */
  url: string | null;
  qrUrl: string | null;
  /** Leave the code's place empty: an unreleased print has nothing to link to. */
  noQr?: boolean;
}

export function printMetaFor(
  grid: Pick<StudioGrid, "size" | "label" | "plates">,
  issued: IssuedGrid | null
): PrintMeta {
  const side = Math.round(Math.sqrt(grid.size));
  const p = PRINT_SIZES[grid.size];
  const rule = grid.label.replace("←", "facing left").replace("→", "facing right");
  const span = captureSpan(grid.plates);
  return {
    title: issued ? formatGridNumber(issued.number) : "Grid No. ___",
    lines: [
      `${side}×${side} · ${p.wCm}×${p.hCm} cm · 1/1 · ${
        issued ? `issued ${issued.issuedAt}` : "issued on first export"
      }`,
      span ? `${rule} · captured ${span}` : rule,
    ],
    url: issued ? shortGridUrl(issued.url) : null,
    qrUrl: issued ? taggedUrl(issued.url, "print") : null,
  };
}

/**
 * The footer of a lab test: same geometry as a print, no number, and a QR code
 * to the Prints page so the code can be scanned on paper. A test file issues
 * and spends nothing (adr/0010).
 */
export function testPrintMeta(
  grid: Pick<StudioGrid, "size" | "label" | "plates">,
  siteUrl: string
): PrintMeta {
  const side = Math.round(Math.sqrt(grid.size));
  const p = PRINT_SIZES[grid.size];
  const url = `${siteUrl}/prints`;
  return {
    title: "Test print",
    lines: [`${side}×${side} · ${p.wCm}×${p.hCm} cm · not for sale`, printMetaFor(grid, null).lines[1]],
    url: shortGridUrl(url),
    qrUrl: taggedUrl(url, "test"),
  };
}

/**
 * Footer proportions as a share of print width, shared by the canvas export
 * and the on-screen previews.
 */
export const PRINT_FOOTER = {
  height: 96 / 1080,
  title: 26 / 1080,
  line: 19 / 1080,
  gapAboveGrid: 18 / 1080,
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
