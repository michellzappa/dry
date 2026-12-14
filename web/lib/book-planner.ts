import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  labelFor,
  timeOfDayFor,
} from "@/lib/format";
import { TAXONOMY_NL_LABELS } from "@/lib/i18n";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

export type PageLayout =
  | "1x1"
  | "2x2"
  | "3x3"
  | "4x4"
  | "section"
  | "blank"
  | "essay"
  | "process"
  | "map"
  | "stats"
  | "distributions"
  | "colophon";

export type BookGrouping =
  | "bagOrigin"
  | "bagColor"
  | "bikeBrand"
  | "neighborhood"
  | "bikeState"
  | "saddleFacing"
  | "timeOfDay"
  | "chronological"
  | "visual";

export type DensityPreset = "editorial100" | "1x1" | "2x2" | "3x3" | "4x4";

export type FacingAlignment = "gutter" | "outward" | "grouped" | "off";

export type ScaleMatching = "cluster" | "closeToWide" | "wideToClose" | "off";

export interface BookPageTextOverride {
  title?: string;
  subtitle?: string;
  body?: string;
}

export interface BookPage {
  id: string;
  slotKey?: string; // stable key for front/back matter text persistence across regenerations
  layout: PageLayout;
  title?: string;
  subtitle?: string;
  body?: string;
  slots: string[];
}

export const CURRENT_PLANNER_VERSION = 2;

export interface BookPlan {
  schemaVersion: 1;
  plannerVersion?: number;
  updatedAt: string;
  title: string;
  coverSpecimenId?: string | null;
  targetPages: number;
  grouping: BookGrouping;
  preset: DensityPreset;
  facingAlignment?: FacingAlignment;
  scaleMatching?: ScaleMatching;
  separateNightSection?: boolean;
  pages: BookPage[];
  pinnedHeroIds?: string[];
  pinned2x2Ids?: string[];
  excludedIds: string[];
  customTexts?: Record<string, BookPageTextOverride>;
}

export interface BookGeneratorOptions {
  targetPages: number;
  grouping: BookGrouping;
  preset: DensityPreset;
  highResOnly: boolean;
  facingAlignment: FacingAlignment;
  scaleMatching: ScaleMatching;
  separateNightSection?: boolean;
  includeSectionPages: boolean;
  coverSpecimenId?: string | null;
  pinnedHeroIds?: string[];
  pinned2x2Ids?: string[];
  excludedIds?: string[];
  customTexts?: Record<string, BookPageTextOverride>;
}

export const FACING_ALIGNMENT_OPTIONS: Array<{
  id: FacingAlignment;
  label: string;
}> = [
  { id: "gutter", label: "In (→ | ←)" },
  { id: "outward", label: "Out (← | →)" },
  { id: "grouped", label: "Same way" },
  { id: "off", label: "Ignore" },
];

export const SCALE_MATCHING_OPTIONS: Array<{
  id: ScaleMatching;
  label: string;
}> = [
  { id: "cluster", label: "Match per page" },
  { id: "closeToWide", label: "Close to wide" },
  { id: "wideToClose", label: "Wide to close" },
  { id: "off", label: "Ignore" },
];

export const BOOK_STORAGE_KEY = "dry-book-plan-v3";

export const GROUPING_OPTIONS: Array<{ id: BookGrouping; label: string }> = [
  { id: "bagOrigin", label: "Bag origin" },
  { id: "bagColor", label: "Bag color" },
  { id: "bikeBrand", label: "Bike brand" },
  { id: "neighborhood", label: "Neighborhood" },
  { id: "visual", label: "Visual flow" },
  { id: "chronological", label: "Chronological" },
  { id: "timeOfDay", label: "Time of day" },
  { id: "bikeState", label: "Bike state" },
  { id: "saddleFacing", label: "Saddle facing" },
];

export const PRESET_OPTIONS: Array<{ id: DensityPreset; label: string }> = [
  { id: "editorial100", label: "Editorial mix" },
  { id: "1x1", label: "1x1 Full page" },
  { id: "2x2", label: "2x2 Grid" },
  { id: "3x3", label: "3x3 Grid" },
  { id: "4x4", label: "4x4 Grid" },
];

export const LAYOUT_OPTIONS: Array<{ id: PageLayout; label: string }> = [
  { id: "1x1", label: "1x1" },
  { id: "2x2", label: "2x2" },
  { id: "3x3", label: "3x3" },
  { id: "4x4", label: "4x4" },
  { id: "essay", label: "Essay" },
  { id: "process", label: "Model" },
  { id: "map", label: "Map" },
  { id: "stats", label: "Graphs" },
  { id: "distributions", label: "Distribs" },
  { id: "colophon", label: "Colophon" },
  { id: "section", label: "Title" },
  { id: "blank", label: "Blank" },
];

export function layoutCapacity(layout: PageLayout): number {
  switch (layout) {
    case "1x1":
      return 1;
    case "2x2":
      return 4;
    case "3x3":
      return 9;
    case "4x4":
      return 16;
    case "section":
    case "blank":
    case "essay":
    case "process":
    case "map":
    case "stats":
    case "distributions":
    case "colophon":
      return 0;
  }
}

export const DEFAULT_ESSAY_BODY = [
  "In Amsterdam, people leave multi-thousand-euro electric bikes on the street all year, half the time not even locked to anything, then keep the saddle dry with a supermarket bag or whatever plastic was in their pocket. It takes real everyday trust, and a very Dutch lack of fuss, for that pairing to look completely ordinary. The contrast got to me.",
  "The oldest photo in this book is from March 2024, days after I last moved back to Amsterdam. I do not own an electric bike and I barely cycle; I get around almost entirely on foot in my own buurt. Walking the same streets every day, I started noticing covered saddles everywhere and dropping the shots into an Apple Photos album. For a long time that was all it was: a messy, chronological pile of photos on my phone, full of duplicates, uneven framing, and my own walking bias.",
  "Sorting hundreds of shots by hand would have killed the curiosity, so I treated it as a centaur project: half human, half machine. I used AI to build a small Mac app around a local vision model, learning with the software as I went. I decide what matters and tag a handful of bags myself; the machine handles the work I could never do manually, grouping duplicates, reading printed shop names, separating bag colour from store brand, and measuring which way each saddle faces and how much of the frame it fills.",
  "What came out the other side is not a complete survey of Amsterdam, just one walker's record of a small local habit. Nearly half the bikes in these pages were photographed on days when it did not rain at all. The bags just stay on, waiting for the next cloud.",
].join("\n\n");

export const DEFAULT_ESSAY_BODY_NL = [
  "In Amsterdam laten mensen elektrische fietsen van duizenden euro's het hele jaar op straat staan, de helft van de tijd niet eens ergens aan vast, en houden ze het zadel droog met een supermarkttasje of wat voor stukje plastic er in hun zak zat. Daar is echt alledaags vertrouwen voor nodig, en een heel Nederlandse nuchterheid, om die combinatie volkomen gewoon te vinden. Dat contrast liet me niet meer los.",
  "De oudste foto in dit boek is van maart 2024, een paar dagen nadat ik voor het laatst terugverhuisde naar Amsterdam. Ik heb geen elektrische fiets en fiets nauwelijks; ik verplaats me bijna volledig te voet door mijn eigen buurt. Omdat ik elke dag door dezelfde straten loop, begonnen de bedekte zadels me overal op te vallen en verzamelde ik ze in een Apple Foto's-album. Lange tijd was het niets meer dan een rommelige, chronologische stapel foto's op mijn telefoon, vol dubbele opnamen, wisselende uitsneden en mijn eigen looproutes.",
  "Honderden foto's met de hand uitzoeken had de nieuwsgierigheid de das omgedaan, dus pakte ik het aan als een centaur-project: half mens, half machine. Ik gebruikte AI om een kleine Mac-app te bouwen rond een lokaal beeldmodel, en leerde gaandeweg met de software mee. Ik bepaal wat telt en label zelf een handvol tasjes; de machine doet het werk waar je met de hand niet aan begint: dubbele opnamen samenvoegen, gedrukte winkelnamen lezen, taskleur loshouden van merk, en meten welke kant het zadel op wijst en hoeveel van het kader het vult.",
  "Wat eruit kwam is geen volledig onderzoek naar Amsterdam, alleen het verslag van een voetganger over een kleine lokale gewoonte. Bijna de helft van de fietsen in dit boek werd gefotografeerd op dagen zonder een druppel regen. De tasjes blijven gewoon zitten, wachtend op de volgende bui.",
].join("\n\n");

export const DEFAULT_METHOD_1_BODY = [
  "A general cloud vision API knows nothing about Dutch supermarket bags. Ask it to label a crumpled blue saddle cover and it returns 'plastic' or 'bicycle'. Instead, I built a small centaur tool on my Mac using Apple Vision: I bring the curiosity and the ground truth, and the model extends what I can notice and sort. It runs locally, learns only from tags I have verified myself, and never overrides a human label or trains on its own guesses.",
  "For every 4:5 crop, the app extracts five local signals: a Vision FeaturePrint vector for shape and texture, a 24-bin colour histogram sampled from the centre of the saddle (16 hues plus 8 greyscale steps from black to white), Dutch and English OCR for any printed lettering, an attention-saliency score for how much of the frame the bag fills, and a left/right orientation score.",
].join("\n\n");

export const DEFAULT_METHOD_1_BODY_NL = [
  "Een algemene cloud-API weet niets van Nederlandse supermarkttasjes. Vraag je om een verkreukelde blauwe zadelhoes te benoemen, dan komt er 'plastic' of 'fiets' terug. Daarom bouwde ik op mijn Mac een klein centaur-hulpmiddel met Apple Vision: ik lever de nieuwsgierigheid en de voorbeelden, het model vergroot wat ik kan zien en ordenen. Het draait lokaal, leert uitsluitend van labels die ik zelf heb gecontroleerd, en overschrijft nooit een menselijk oordeel.",
  "Voor elke 4:5-uitsnede haalt de app vijf lokale signalen uit het beeld: een FeaturePrint-vector voor vorm en textuur, een 24-bins kleurhistogram uit het midden van het zadel (16 tinten plus 8 grijswaarden van zwart naar wit), Nederlandse en Engelse OCR voor elke zichtbare letter, een opvallendheidsscore voor hoeveel van het kader het tasje vult, en een links/rechts-richting.",
].join("\n\n");

export const DEFAULT_METHOD_2_BODY = [
  "When a new bike arrives, the model does not rely on fixed rules. It measures cosine similarity between the new photo's FeaturePrint and every hand-verified plate in my library, then ranks the closest neighbours. Because colour and shop origin stay on separate axes, a blue bag turned inside out remains just Blue instead of being forced into Albert Heijn. A yellow plastic scrap is never assumed to be Jumbo unless the print or folds back it up.",
  "Before any guess appears on the site or in this book, it has to clear a confidence threshold tested by leave-one-out cross-validation: hiding each verified plate in turn and checking whether the rest of the library predicts it accurately. Unsure guesses stay blank until I look at them.",
].join("\n\n");

export const DEFAULT_METHOD_2_BODY_NL = [
  "Wanneer een nieuwe fiets binnenkomt, gebruikt het model geen vaste regels. Het meet de cosinusgelijkenis tussen de FeaturePrint van de nieuwe foto en elke handmatig gecontroleerde plaat in de bibliotheek. Doordat kleur en winkel gescheiden blijven, blijft een binnenstebuiten gekeerd blauw tasje gewoon Blauw in plaats van automatisch Albert Heijn. Elke gok moet een drempelwaarde halen, getoetst met leave-one-out kruisvalidatie.",
  "Diezelfde lokale signalen bepalen ook het ritme van dit boek. Herkenbare merken openen op straatfrequentie, merkloze tasjes clusteren op kleur en beeldgelijkenis, opvallendheid groepeert close-ups bij close-ups, en zadels richten zich over de spreads naar de rug of juist naar de snijrand.",
].join("\n\n");

export const DEFAULT_METHOD_BODY = DEFAULT_METHOD_1_BODY;
export const DEFAULT_METHOD_BODY_NL = DEFAULT_METHOD_1_BODY_NL;

export function buildColophonBody(specimens: BundleSpecimen[]): string {
  const sortedDates = specimens
    .map((s) => s.capturedAt)
    .filter((d) => typeof d === "string" && d.length >= 7)
    .sort();
  const formatMonthYear = (iso: string, locale: "en" | "nl") => {
    const dt = new Date(iso);
    if (Number.isNaN(dt.getTime())) return iso.slice(0, 4);
    return new Intl.DateTimeFormat(locale === "nl" ? "nl-NL" : "en-US", {
      month: "long",
      year: "numeric",
      timeZone: "UTC",
    }).format(dt);
  };
  const firstIso = sortedDates[0];
  const lastIso = sortedDates[sortedDates.length - 1];
  const enSpan =
    firstIso && lastIso
      ? ` between ${formatMonthYear(firstIso, "en")} and ${formatMonthYear(lastIso, "en")}`
      : "";
  const nlSpan =
    firstIso && lastIso
      ? ` tussen ${formatMonthYear(firstIso, "nl")} en ${formatMonthYear(lastIso, "nl")}`
      : "";
  const yearTag =
    firstIso && lastIso
      ? firstIso.slice(0, 4) === lastIso.slice(0, 4)
        ? ` (${firstIso.slice(0, 4)})`
        : ` (${firstIso.slice(0, 4)}-${lastIso.slice(0, 4)})`
      : "";

  return [
    `Dry Amsterdam, Volume I / Deel I${yearTag}`,
    `Photographed in Amsterdam by Michell Zappa${enSpan}. Curated on macOS and classified with an on-device Apple Vision model trained on hand-verified sightings. Live archive and map at dry.amsterdam.`,
    `Gefotografeerd in Amsterdam door Michell Zappa${nlSpan}. Samengesteld op macOS en ingedeeld met een lokaal Apple Vision-model, getraind op handmatig gecontroleerde waarnemingen. Live archief en kaart op dry.amsterdam.`,
    "dry.amsterdam  /  @dry.ams",
  ].join("\n\n");
}

export const DEFAULT_COLOPHON_BODY = [
  "Dry Amsterdam, Volume I / Deel I",
  "Photographed in Amsterdam by Michell Zappa. Curated on macOS and classified with an on-device Apple Vision model trained on hand-verified sightings. Live archive and map at dry.amsterdam.",
  "Gefotografeerd in Amsterdam door Michell Zappa. Samengesteld op macOS en ingedeeld met een lokaal Apple Vision-model, getraind op handmatig gecontroleerde waarnemingen. Live archief en kaart op dry.amsterdam.",
  "dry.amsterdam  /  @dry.ams",
].join("\n\n");

function bilingualChapterTitle(groupKey: string, label: string): string {
  if (groupKey === "__night__") return "Night / Nacht";
  const nl = TAXONOMY_NL_LABELS[groupKey.toLowerCase()];
  if (nl && nl.toLowerCase() !== label.toLowerCase()) {
    return `${label} / ${nl}`;
  }
  return label;
}

/**
 * Relative scale of the bag/saddle in the 4:5 frame (0 = wide/distant, 1 = tight close-up).
 * Uses Apple Vision attention saliency coverage when available, falling back to
 * focal length + digital zoom proxy until the Mac app finishes backfilling.
 */
export function subjectScale(specimen: BundleSpecimen): number {
  const coverage = specimen.ml?.subjectFrameCoverage;
  if (typeof coverage === "number" && Number.isFinite(coverage)) {
    return Math.min(1, Math.max(0, coverage));
  }
  const focal = specimen.camera.focalLength35mm ?? 50;
  const zoom = specimen.camera.digitalZoomRatio ?? 1;
  const effectiveFocal = focal * Math.max(1, zoom);
  // Map ~24mm..240mm onto 0.1..0.9
  return Math.min(0.9, Math.max(0.1, (effectiveFocal - 24) / 240));
}

export function formatScaleLabel(specimen: BundleSpecimen): string {
  const coverage = specimen.ml?.subjectFrameCoverage;
  if (typeof coverage === "number" && Number.isFinite(coverage)) {
    return `${Math.round(coverage * 100)}% frame`;
  }
  if (specimen.camera.focalLength35mm) {
    return `${specimen.camera.focalLength35mm}mm`;
  }
  return "est. scale";
}

export function layoutGridClass(layout: PageLayout): string {
  switch (layout) {
    case "1x1":
      return "grid-cols-1";
    case "2x2":
      return "grid-cols-2";
    case "3x3":
      return "grid-cols-3";
    case "4x4":
      return "grid-cols-4";
    default:
      return "grid-cols-1";
  }
}

let pageIdCounter = 0;

export function createPageId(): string {
  pageIdCounter += 1;
  return `p-${Date.now().toString(36)}-${pageIdCounter.toString(36)}`;
}

function specimenHeroScore(s: BundleSpecimen): number {
  let score = 0;
  if (!s.framing.belowResolutionFloor) score += 1200;
  score += Math.min(400, Math.round(s.framing.effectiveLongEdgePx / 10));
  const zoom = s.camera.digitalZoomRatio ?? 1;
  if (zoom > 1.2) {
    score -= Math.round((zoom - 1.2) * 220);
  }
  if (s.ml?.bagOriginSource === "human") score += 200;
  if (s.taxonomy.bagOrigin) score += 80;
  if (s.taxonomy.bikeBrand) score += 40;
  return score;
}

const GENERIC_TRAILING_KEYS = new Set([
  "unbranded",
  "produce",
  "mailer",
  "tote",
  "other",
]);

const UNLABELED_TRAILING_KEYS = new Set(["__unlabeled__", "unknown"]);

function groupSortTier(key: string): number {
  const lowered = key.trim().toLowerCase();
  if (UNLABELED_TRAILING_KEYS.has(lowered)) return 2;
  if (GENERIC_TRAILING_KEYS.has(lowered)) return 1;
  return 0;
}

const MISC_COLOR_ORDER: Record<string, number> = {
  clear: 0,
  white: 1,
  grey: 2,
  black: 3,
  blue: 4,
  green: 5,
  yellow: 6,
  orange: 7,
  red: 8,
  multicolor: 9,
  other: 10,
};

function colorRankFor(s: BundleSpecimen): number {
  const c = s.taxonomy.bagColor?.trim().toLowerCase();
  if (c && Object.prototype.hasOwnProperty.call(MISC_COLOR_ORDER, c)) {
    return MISC_COLOR_ORDER[c];
  }
  return 99;
}

function hexLightness(hex: string | null | undefined): number {
  if (!hex || !/^#[0-9a-fA-F]{6}$/.test(hex)) return 0.5;
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  return 0.299 * r + 0.587 * g + 0.114 * b;
}

function orderByEmbeddingChain(items: BundleSpecimen[]): BundleSpecimen[] {
  const withEmb = items.filter(
    (s) =>
      typeof s.ml?.embeddingX === "number" &&
      typeof s.ml?.embeddingY === "number"
  );
  const withoutEmb = items.filter(
    (s) =>
      typeof s.ml?.embeddingX !== "number" ||
      typeof s.ml?.embeddingY !== "number"
  );
  if (withEmb.length <= 2) {
    return [...withEmb, ...withoutEmb];
  }
  const remaining = [...withEmb].sort(
    (a, b) => specimenHeroScore(b) - specimenHeroScore(a)
  );
  const chain: BundleSpecimen[] = [remaining.shift()!];
  while (remaining.length > 0) {
    const prev = chain[chain.length - 1];
    const px = prev.ml!.embeddingX as number;
    const py = prev.ml!.embeddingY as number;
    let bestIdx = 0;
    let bestDist = Infinity;
    for (let i = 0; i < remaining.length; i += 1) {
      const dx = (remaining[i].ml!.embeddingX as number) - px;
      const dy = (remaining[i].ml!.embeddingY as number) - py;
      const d = dx * dx + dy * dy;
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    chain.push(remaining.splice(bestIdx, 1)[0]);
  }
  return [...chain, ...withoutEmb];
}

function pickRecurringComboPairs(
  pool: BundleSpecimen[],
  maxPairs: number
): Array<{ earlier: BundleSpecimen; later: BundleSpecimen; daysApart: number }> {
  if (maxPairs <= 0 || pool.length < 10) return [];
  const candidates: Array<{
    a: BundleSpecimen;
    b: BundleSpecimen;
    daysApart: number;
    score: number;
  }> = [];

  for (let i = 0; i < pool.length; i += 1) {
    const a = pool[i];
    if (
      a.framing.belowResolutionFloor ||
      typeof a.ml?.embeddingX !== "number" ||
      typeof a.ml?.embeddingY !== "number"
    ) {
      continue;
    }
    for (let j = i + 1; j < pool.length; j += 1) {
      const b = pool[j];
      if (
        b.framing.belowResolutionFloor ||
        typeof b.ml?.embeddingX !== "number" ||
        typeof b.ml?.embeddingY !== "number"
      ) {
        continue;
      }
      if (
        a.taxonomy.bagColor &&
        b.taxonomy.bagColor &&
        a.taxonomy.bagColor !== b.taxonomy.bagColor
      ) {
        continue;
      }
      if (
        a.taxonomy.bikeBrand &&
        b.taxonomy.bikeBrand &&
        a.taxonomy.bikeBrand !== b.taxonomy.bikeBrand
      ) {
        continue;
      }
      const timeA = Date.parse(a.capturedAt);
      const timeB = Date.parse(b.capturedAt);
      if (Number.isNaN(timeA) || Number.isNaN(timeB)) continue;
      const daysApart = Math.round(Math.abs(timeA - timeB) / 86_400_000);
      if (daysApart < 14) continue;

      const dist = Math.hypot(
        (a.ml.embeddingX as number) - (b.ml.embeddingX as number),
        (a.ml.embeddingY as number) - (b.ml.embeddingY as number)
      );
      if (dist > 0.028) continue;

      const diffNeighborhood =
        formatNeighborhood(a) !== formatNeighborhood(b) ? 1 : 0;
      const score =
        (0.03 - dist) * 1000 +
        diffNeighborhood * 12 +
        Math.min(10, daysApart / 45);
      candidates.push({ a, b, daysApart, score });
    }
  }

  candidates.sort((x, y) => y.score - x.score);
  const used = new Set<string>();
  const picked: Array<{
    earlier: BundleSpecimen;
    later: BundleSpecimen;
    daysApart: number;
  }> = [];

  for (const c of candidates) {
    if (picked.length >= maxPairs) break;
    if (used.has(c.a.id) || used.has(c.b.id)) continue;
    used.add(c.a.id);
    used.add(c.b.id);
    const [earlier, later] =
      c.a.capturedAt <= c.b.capturedAt ? [c.a, c.b] : [c.b, c.a];
    picked.push({ earlier, later, daysApart: c.daysApart });
  }

  // Remove picked specimens from pool in-place.
  if (used.size > 0) {
    for (let i = pool.length - 1; i >= 0; i -= 1) {
      if (used.has(pool[i].id)) {
        pool.splice(i, 1);
      }
    }
  }

  return picked;
}

function isNamedGroup(key: string): boolean {
  return groupSortTier(key) === 0;
}

export function pageSideForIndex(pageIndex: number): "verso" | "recto" {
  // Page 1 (index 0) is right-hand recto; even indices are recto, odd are verso.
  return pageIndex % 2 === 0 ? "recto" : "verso";
}

export function desiredFacingForPage(
  pageIndex: number,
  alignment: FacingAlignment = "gutter"
): "right" | "left" {
  const isVerso = pageSideForIndex(pageIndex) === "verso";
  if (alignment === "outward") {
    // Verso (left page) faces left toward outer trim; recto (right page) faces right toward outer trim.
    return isVerso ? "left" : "right";
  }
  // Verso (left page) faces right into the gutter; recto (right page) faces left into the gutter.
  return isVerso ? "right" : "left";
}

const BRAND_SIGNATURE_COLORS: Record<string, string[]> = {
  "albert-heijn": ["blue"],
  jumbo: ["yellow", "orange"],
  lidl: ["blue", "yellow"],
  dirk: ["red"],
  hema: ["red", "white"],
  etos: ["black", "white"],
  praxis: ["yellow", "orange"],
  kruidvat: ["red", "yellow"],
  ikea: ["blue", "yellow"],
};

function pickChapterOpener(
  pool: BundleSpecimen[],
  groupKey: string,
  pageIndex: number,
  alignment: FacingAlignment
): BundleSpecimen | null {
  if (pool.length === 0) return null;
  const sigColors = BRAND_SIGNATURE_COLORS[groupKey.toLowerCase()] ?? [];
  const desiredFacing =
    alignment === "gutter" || alignment === "outward"
      ? desiredFacingForPage(pageIndex, alignment)
      : null;

  let bestIdx = 0;
  let bestScore = -Infinity;
  for (let i = 0; i < pool.length; i += 1) {
    const s = pool[i];
    let score = 0;
    // Never open a daytime brand chapter with a nighttime shot if a daytime shot exists.
    if (groupKey !== "__night__" && timeOfDayFor(s.capturedAt) !== "night") score += 100;
    // Prefer the brand's signature bag color over inverted/white/grey/black outliers.
    if (sigColors.length > 0 && s.taxonomy.bagColor && sigColors.includes(s.taxonomy.bagColor)) {
      score += 40;
    }
    // Prefer full-resolution plates for 1x1 openers.
    if (!s.framing.belowResolutionFloor) score += 20;
    if (s.framing.effectiveLongEdgePx >= 3000) score += 10;
    // Prefer matching page-side saddle facing.
    if (desiredFacing && s.taxonomy.saddleFacing === desiredFacing) score += 15;
    // Slight preference for earlier items to break ties deterministically.
    score -= i * 0.01;
    if (score > bestScore) {
      bestScore = score;
      bestIdx = i;
    }
  }
  return pool.splice(bestIdx, 1)[0] ?? null;
}

/**
 * Pulls up to `count` sequential plates from a group's pool while honoring
 * page-side seat alignment (inward toward gutter or outward toward trim).
 */
function takeAlignedBatch(
  pool: BundleSpecimen[],
  count: number,
  pageIndex: number,
  alignment: FacingAlignment
): BundleSpecimen[] {
  if (count <= 0 || pool.length === 0) return [];
  if (alignment === "off" || alignment === "grouped") {
    return pool.splice(0, count);
  }

  const desired = desiredFacingForPage(pageIndex, alignment);
  const picked: BundleSpecimen[] = [];

  // Pass 1: exact matching saddle facing, preserving sequential order.
  for (let i = 0; i < pool.length && picked.length < count; ) {
    if (pool[i].taxonomy.saddleFacing === desired) {
      picked.push(pool.splice(i, 1)[0]);
    } else {
      i += 1;
    }
  }

  // Pass 2: neutral/unknown facing before borrowing from the opposite direction.
  for (let i = 0; i < pool.length && picked.length < count; ) {
    const f = pool[i].taxonomy.saddleFacing;
    if (f !== "left" && f !== "right") {
      picked.push(pool.splice(i, 1)[0]);
    } else {
      i += 1;
    }
  }

  // Pass 3: remaining plates if pool for this direction is exhausted.
  while (pool.length > 0 && picked.length < count) {
    picked.push(pool.shift()!);
  }

  return picked;
}

function orderGroupedByFacing(items: BundleSpecimen[]): BundleSpecimen[] {
  const rightFacing = items.filter((s) => s.taxonomy.saddleFacing === "right");
  const leftFacing = items.filter((s) => s.taxonomy.saddleFacing === "left");
  const other = items.filter(
    (s) =>
      s.taxonomy.saddleFacing !== "right" && s.taxonomy.saddleFacing !== "left"
  );
  return [...rightFacing, ...leftFacing, ...other];
}

function groupSpecimens(
  specimens: BundleSpecimen[],
  taxonomy: TaxonomyCatalog,
  grouping: BookGrouping,
  facingAlignment: FacingAlignment,
  scaleMatching: ScaleMatching
): Array<{ key: string; label: string; items: BundleSpecimen[] }> {
  if (grouping === "chronological") {
    const sorted = [...specimens].sort((a, b) =>
      a.capturedAt.localeCompare(b.capturedAt)
    );
    const byMonth = new Map<string, BundleSpecimen[]>();
    for (const item of sorted) {
      const month = item.capturedAt.slice(0, 7) || "Unknown";
      const list = byMonth.get(month) ?? [];
      list.push(item);
      byMonth.set(month, list);
    }
    return [...byMonth.entries()].map(([month, items]) => ({
      key: month,
      label: month,
      items,
    }));
  }

  if (grouping === "visual") {
    const withEmb = specimens.filter(
      (s) =>
        typeof s.ml?.embeddingX === "number" &&
        typeof s.ml?.embeddingY === "number"
    );
    const withoutEmb = specimens.filter(
      (s) =>
        typeof s.ml?.embeddingX !== "number" ||
        typeof s.ml?.embeddingY !== "number"
    );
    const ordered = [...withEmb].sort((a, b) => {
      const angA = Math.atan2(
        (a.ml?.embeddingY ?? 0.5) - 0.5,
        (a.ml?.embeddingX ?? 0.5) - 0.5
      );
      const angB = Math.atan2(
        (b.ml?.embeddingY ?? 0.5) - 0.5,
        (b.ml?.embeddingX ?? 0.5) - 0.5
      );
      return angA - angB;
    });
    const combined = [...ordered, ...withoutEmb];
    const bucketCount = Math.min(8, Math.max(1, Math.ceil(combined.length / 80)));
    const bucketSize = Math.ceil(combined.length / bucketCount);
    const groups: Array<{ key: string; label: string; items: BundleSpecimen[] }> =
      [];
    for (let i = 0; i < bucketCount; i += 1) {
      const slice = combined.slice(i * bucketSize, (i + 1) * bucketSize);
      if (slice.length > 0) {
        groups.push({
          key: `cluster-${i + 1}`,
          label: `Sequence ${i + 1}`,
          items: slice,
        });
      }
    }
    return groups;
  }

  const map = new Map<string, { label: string; items: BundleSpecimen[] }>();
  for (const s of specimens) {
    let key = "__unlabeled__";
    let label = "Unlabeled";
    if (grouping === "bagOrigin") {
      if (s.taxonomy.bagOrigin) {
        key = s.taxonomy.bagOrigin;
        label = labelFor(key, taxonomy.bagOrigin);
      }
    } else if (grouping === "bagColor") {
      if (s.taxonomy.bagColor) {
        key = s.taxonomy.bagColor;
        label = labelFor(key, taxonomy.bagColor);
      }
    } else if (grouping === "bikeBrand") {
      if (s.taxonomy.bikeBrand) {
        key = s.taxonomy.bikeBrand;
        label = labelFor(key, taxonomy.bikeBrand);
      }
    } else if (grouping === "neighborhood") {
      const n = formatNeighborhood(s);
      key = n.toLowerCase();
      label = n;
    } else if (grouping === "bikeState") {
      if (s.taxonomy.bikeState) {
        key = s.taxonomy.bikeState;
        label = labelFor(key, taxonomy.bikeState ?? BIKE_STATE_FALLBACK_OPTIONS);
      }
    } else if (grouping === "saddleFacing") {
      if (s.taxonomy.saddleFacing) {
        key = s.taxonomy.saddleFacing;
        label = labelFor(
          key,
          taxonomy.saddleFacing ?? SADDLE_FACING_FALLBACK_OPTIONS
        );
      }
    } else if (grouping === "timeOfDay") {
      const tod = timeOfDayFor(s.capturedAt);
      if (tod) {
        key = tod;
        label = labelFor(tod, TIME_OF_DAY_OPTIONS);
      }
    }

    const entry = map.get(key) ?? { label, items: [] };
    entry.items.push(s);
    map.set(key, entry);
  }

  const groups = [...map.entries()].map(([key, { label, items }]) => {
    const scored = [...items].sort(
      (a, b) => specimenHeroScore(b) - specimenHeroScore(a)
    );
    const hero = scored[0];
    let rest = scored.slice(1);
    if (!isNamedGroup(key) && grouping !== "bagColor") {
      // Cluster misc/unbranded/unlabeled bags by bagColor (clear together, white together,
      // blue together, etc.), then chain visually similar shapes/textures inside each color
      // block using a nearest-neighbor Vision embedding walk.
      const byColor = new Map<number, BundleSpecimen[]>();
      for (const item of rest) {
        const rank = colorRankFor(item);
        const list = byColor.get(rank) ?? [];
        list.push(item);
        byColor.set(rank, list);
      }
      rest = [...byColor.entries()]
        .sort((a, b) => a[0] - b[0])
        .flatMap(([, itemsInColor]) => orderByEmbeddingChain(itemsInColor));
    } else if (scaleMatching === "cluster") {
      // Group into scale bands with crisp mid-scale shots first (so p.10 opens with
      // strong, balanced plates instead of extreme cropped/blurry close-ups), and
      // rank by hero quality within each band so dense grids absorb weaker shots.
      const bandOrder = (s: BundleSpecimen): number => {
        if (s.framing.belowResolutionFloor) return 4;
        const sc = subjectScale(s);
        if (sc >= 0.35 && sc <= 0.68) return 0; // balanced medium framing first
        if (sc > 0.68 && sc <= 0.85) return 1; // clean close-ups
        if (sc < 0.35) return 2; // wider street views
        return 3; // extreme tight crops last
      };
      rest = [...rest].sort((a, b) => {
        const bDiff = bandOrder(a) - bandOrder(b);
        if (bDiff !== 0) return bDiff;
        const qDiff = specimenHeroScore(b) - specimenHeroScore(a);
        if (Math.abs(qDiff) >= 80) return qDiff;
        return subjectScale(b) - subjectScale(a);
      });
    } else if (scaleMatching === "closeToWide") {
      rest = [...rest].sort((a, b) => subjectScale(b) - subjectScale(a));
    } else if (scaleMatching === "wideToClose") {
      rest = [...rest].sort((a, b) => subjectScale(a) - subjectScale(b));
    }
    const ordered = hero ? [hero, ...rest] : rest;
    const finalItems =
      facingAlignment === "grouped" ? orderGroupedByFacing(ordered) : ordered;
    return { key, label, items: finalItems };
  });

  groups.sort((a, b) => {
    const tierDiff = groupSortTier(a.key) - groupSortTier(b.key);
    if (tierDiff !== 0) return tierDiff;
    if (b.items.length !== a.items.length) return b.items.length - a.items.length;
    return a.label.localeCompare(b.label);
  });

  // Collapse tiny singleton/orphan groups (< 4 plates) into "Other" so we never emit
  // sparse 1-of-9 or 2-of-9 pages for rare brands or unbranded stragglers.
  if (grouping === "bagOrigin") {
    const kept: Array<{ key: string; label: string; items: BundleSpecimen[] }> = [];
    const overflowItems: BundleSpecimen[] = [];
    for (const g of groups) {
      if (g.key !== "other" && g.key !== "__unlabeled__" && g.items.length < 4) {
        overflowItems.push(...g.items);
      } else {
        kept.push(g);
      }
    }
    if (overflowItems.length > 0) {
      const otherGroup = kept.find((g) => g.key === "other");
      if (otherGroup) {
        otherGroup.items.push(...overflowItems);
      } else {
        kept.push({ key: "other", label: "Other", items: overflowItems });
      }
    }
    return kept;
  }

  return groups;
}

function packChunkedAligned(
  items: BundleSpecimen[],
  layout: "1x1" | "2x2" | "3x3" | "4x4",
  chapterTitle: string,
  startPageIndex: number,
  alignment: FacingAlignment
): BookPage[] {
  const cap = layoutCapacity(layout);
  const pool = [...items];
  const pages: BookPage[] = [];
  while (pool.length > 0) {
    const pageIdx = startPageIndex + pages.length;
    const batch = takeAlignedBatch(pool, cap, pageIdx, alignment);
    pages.push({
      id: createPageId(),
      layout,
      title: chapterTitle,
      slots: batch.map((s) => s.id),
    });
  }
  return pages;
}

export function generateBookPlan(
  specimens: BundleSpecimen[],
  taxonomy: TaxonomyCatalog,
  options: BookGeneratorOptions
): BookPlan {
  const excludedSet = new Set(options.excludedIds ?? []);
  const pinnedHeroSet = new Set(
    (options.pinnedHeroIds ?? []).filter((id) => !excludedSet.has(id))
  );
  const pinned2x2Set = new Set(
    (options.pinned2x2Ids ?? []).filter(
      (id) => !excludedSet.has(id) && !pinnedHeroSet.has(id)
    )
  );
  const customTexts = options.customTexts ?? {};
  const textFor = (
    slotKey: string,
    defaults: BookPageTextOverride
  ): BookPageTextOverride => ({
    title: customTexts[slotKey]?.title ?? defaults.title,
    subtitle: customTexts[slotKey]?.subtitle ?? defaults.subtitle,
    body: customTexts[slotKey]?.body ?? defaults.body,
  });

  const eligible = specimens.filter((s) => {
    if (excludedSet.has(s.id)) return false;
    if (options.highResOnly && s.framing.belowResolutionFloor) return false;
    return true;
  });

  const isNightShot = (s: BundleSpecimen) => timeOfDayFor(s.capturedAt) === "night";
  const nightItems =
    options.separateNightSection && options.grouping !== "timeOfDay"
      ? eligible.filter(isNightShot)
      : [];
  const mainEligible =
    nightItems.length > 0
      ? eligible.filter((s) => !isNightShot(s))
      : eligible;

  const groups = groupSpecimens(
    mainEligible,
    taxonomy,
    options.grouping,
    options.facingAlignment,
    options.scaleMatching
  );

  if (nightItems.length > 0) {
    const scoredNight = [...nightItems].sort(
      (a, b) => specimenHeroScore(b) - specimenHeroScore(a)
    );
    const nightHero = scoredNight[0];
    let nightRest = scoredNight.slice(1);
    if (
      options.scaleMatching === "cluster" ||
      options.scaleMatching === "closeToWide"
    ) {
      nightRest = [...nightRest].sort(
        (a, b) => subjectScale(b) - subjectScale(a)
      );
    } else if (options.scaleMatching === "wideToClose") {
      nightRest = [...nightRest].sort(
        (a, b) => subjectScale(a) - subjectScale(b)
      );
    }
    const orderedNight = nightHero ? [nightHero, ...nightRest] : nightRest;
    groups.push({
      key: "__night__",
      label: "Night",
      items:
        options.facingAlignment === "grouped"
          ? orderGroupedByFacing(orderedNight)
          : orderedNight,
    });
  }

  // Book front matter (bilingual facing spreads where prose matters):
  // p.1  (recto): Cover
  // p.2  (verso): Blank inside cover
  // p.3  (recto): Silent monochrome Amsterdam data-map frontispiece (no text)
  // p.4  (verso): A note on the street (EN)
  // p.5  (recto): Notitie van de straat (NL)
  // p.6  (verso): How the model works (EN)
  // p.7  (recto): Hoe het model werkt (NL)
  // p.8  (verso): What the model sees
  // p.9  (recto): Full-color Amsterdam sightings map
  // p.10 (verso): Field index graphs
  // p.11 (recto): Distributions & 2D vision map
  const pages: BookPage[] = [
    {
      id: createPageId(),
      slotKey: "cover",
      layout: "section",
      title: "Dry Amsterdam",
      subtitle: `${eligible.length} sightings`,
      slots: [],
    },
    {
      id: createPageId(),
      layout: "blank",
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "map-frontispiece",
      layout: "map",
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-street",
      layout: "essay",
      ...textFor("essay-street", {
        title: "A note on the street",
        subtitle: "",
        body: DEFAULT_ESSAY_BODY,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-street-nl",
      layout: "essay",
      ...textFor("essay-street-nl", {
        title: "Notitie van de straat",
        subtitle: "Michell Zappa, Amsterdam",
        body: DEFAULT_ESSAY_BODY_NL,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-method-1",
      layout: "essay",
      ...textFor("essay-method-1", {
        title: "How the model works",
        subtitle: "I · Centaur loop & signals",
        body: DEFAULT_METHOD_1_BODY,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-method-1-nl",
      layout: "essay",
      ...textFor("essay-method-1-nl", {
        title: "Hoe het model werkt",
        subtitle: "I · Centaur-loop & signalen",
        body: DEFAULT_METHOD_1_BODY_NL,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-method-2",
      layout: "essay",
      ...textFor("essay-method-2", {
        title: "Similarity & separation",
        subtitle: "II · Embeddings & colour vs. brand",
        body: DEFAULT_METHOD_2_BODY,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "essay-method-2-nl",
      layout: "essay",
      ...textFor("essay-method-2-nl", {
        title: "Gelijkenis & scheiding",
        subtitle: "II · Embeddings & paginaritme",
        body: DEFAULT_METHOD_2_BODY_NL,
      }),
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "map",
      layout: "map",
      title: "Where I spend my days",
      subtitle: "Amsterdam, 10 m grid",
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "stats",
      layout: "stats",
      title: "Field index",
      subtitle: `${eligible.length} sightings`,
      slots: [],
    },
    {
      id: createPageId(),
      slotKey: "distributions",
      layout: "distributions",
      title: "Distributions & vision map",
      subtitle: "Color, posture & 2D similarity",
      slots: [],
    },
  ];

  const colophonPage: BookPage = {
    id: createPageId(),
    slotKey: "colophon",
    layout: "colophon",
    ...textFor("colophon", {
      title: "Colophon / Colofon",
      body: buildColophonBody(eligible),
    }),
    slots: [],
  };

  if (options.preset !== "editorial100") {
    for (const group of groups) {
      if (options.includeSectionPages && group.items.length >= 4) {
        pages.push({
          id: createPageId(),
          layout: "section",
          title: bilingualChapterTitle(group.key, group.label),
          subtitle: `${group.items.length} sightings / waarnemingen`,
          slots: [],
        });
      }
      const pinnedInGroup = group.items.filter((s) => pinnedHeroSet.has(s.id));
      const restInGroup = group.items.filter((s) => !pinnedHeroSet.has(s.id));
      for (const hero of pinnedInGroup) {
        pages.push({
          id: createPageId(),
          layout: "1x1",
          title: group.label,
          slots: [hero.id],
        });
      }
      pages.push(
        ...packChunkedAligned(
          restInGroup,
          options.preset,
          group.label,
          pages.length,
          options.facingAlignment
        )
      );
    }
    pages.push(colophonPage);

    return {
      schemaVersion: 1,
      plannerVersion: CURRENT_PLANNER_VERSION,
      updatedAt: new Date().toISOString(),
      title: "Dry Amsterdam",
      coverSpecimenId: options.coverSpecimenId ?? null,
      targetPages: options.targetPages,
      grouping: options.grouping,
      preset: options.preset,
      facingAlignment: options.facingAlignment,
      scaleMatching: options.scaleMatching,
      separateNightSection: Boolean(options.separateNightSection),
      pages,
      pinnedHeroIds: [...pinnedHeroSet],
      pinned2x2Ids: [...pinned2x2Set],
      excludedIds: [...excludedSet],
      customTexts,
    };
  }

  // Editorial mix targeting ~targetPages (default 100):
  // Start every chapter (named brands with >= 4 plates + Night chapter) with a large 1x1 hero opener
  // (plus any user-pinned 1x1 heroes), then pick 2x2 / 3x3 / 4x4 dynamically to stay close to the page budget.
  const majorGroups = groups.filter(
    (g) => (isNamedGroup(g.key) || g.key === "__night__") && g.items.length >= 4
  );
  const heroGroupKeys = new Set(majorGroups.slice(0, 22).map((g) => g.key));

  const frontAndBackPages = pages.length + 1; // front matter + colophon
  const plannedFixedPages =
    frontAndBackPages +
    pinnedHeroSet.size +
    heroGroupKeys.size * (options.includeSectionPages ? 2 : 1);
  const remainingBudget = Math.max(12, options.targetPages - plannedFixedPages);
  const nonHeroCount = Math.max(
    0,
    eligible.length - heroGroupKeys.size - pinnedHeroSet.size
  );
  const avgNeededPerPage = nonHeroCount / remainingBudget;

  // Choose base grid + dense grid from average density needed to hit targetPages.
  let primaryGrid: "2x2" | "3x3" | "4x4" = "3x3";
  let secondaryGrid: "2x2" | "3x3" | "4x4" = "2x2";
  if (avgNeededPerPage <= 4.2) {
    primaryGrid = "2x2";
    secondaryGrid = "2x2";
  } else if (avgNeededPerPage <= 7.5) {
    primaryGrid = "3x3";
    secondaryGrid = "2x2";
  } else if (avgNeededPerPage <= 11.5) {
    primaryGrid = "3x3";
    secondaryGrid = "4x4";
  } else {
    primaryGrid = "4x4";
    secondaryGrid = "4x4";
  }

  let platesLeft = nonHeroCount;
  for (let groupIdx = 0; groupIdx < groups.length; groupIdx += 1) {
    const group = groups[groupIdx];
    const isFinalGroup = groupIdx === groups.length - 1;
    const pinnedInGroup: BundleSpecimen[] = [];
    const grouped2x2InGroup: BundleSpecimen[] = [];
    const pool: BundleSpecimen[] = [];
    for (const item of group.items) {
      if (pinnedHeroSet.has(item.id)) {
        pinnedInGroup.push(item);
      } else if (
        pinned2x2Set.has(item.id) ||
        item.taxonomy.bikeState === "mounted"
      ) {
        grouped2x2InGroup.push(item);
      } else {
        pool.push(item);
      }
    }
    if (
      pinnedInGroup.length === 0 &&
      grouped2x2InGroup.length === 0 &&
      pool.length === 0
    ) {
      continue;
    }

    // Reserve the strongest full-res plate of the final chapter as a deliberate
    // 1x1 closing hero right before the colophon so the book always ends on a high.
    let closingHero: BundleSpecimen | null = null;
    if (isFinalGroup && pool.length >= 2) {
      let bestIdx = 0;
      let bestScore = -Infinity;
      for (let i = 0; i < pool.length; i += 1) {
        const s = pool[i];
        const score = specimenHeroScore(s);
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }
      closingHero = pool.splice(bestIdx, 1)[0] ?? null;
      platesLeft = Math.max(0, platesLeft - (closingHero ? 1 : 0));
    }

    const isHeroGroup = heroGroupKeys.has(group.key);
    if (isHeroGroup && options.includeSectionPages) {
      pages.push({
        id: createPageId(),
        layout: "section",
        title: bilingualChapterTitle(group.key, group.label),
        subtitle: `${group.items.length} sightings / waarnemingen`,
        slots: [],
      });
    }

    // 1. Chapter opener: emit at most 1 hero (1x1) at the very start of the chapter.
    //    Any extra pinned 1x1 heroes (e.g. rainbow/special variations) and pinned 2x2 groups
    //    (e.g. riders/people on bikes) are woven into the middle/latter half of the chapter
    //    so every chapter establishes its normal baseline first.
    const openerHero = pinnedInGroup.shift() ?? null;
    if (openerHero) {
      pages.push({
        id: createPageId(),
        layout: "1x1",
        title: group.label,
        slots: [openerHero.id],
      });
    } else if (isHeroGroup) {
      const hero = pickChapterOpener(
        pool,
        group.key,
        pages.length,
        options.facingAlignment
      );
      if (hero) {
        pages.push({
          id: createPageId(),
          layout: "1x1",
          title: group.label,
          slots: [hero.id],
        });
      }
    }

    // Reserve up to 2 recurring-combo facing diptychs (same bike/bag combo photographed
    // weeks or months apart) in large chapters so they land across a facing verso|recto spread.
    const recurringPairs =
      isHeroGroup && pool.length >= 24
        ? pickRecurringComboPairs(pool, pool.length >= 80 ? 2 : 1)
        : [];
    const diptychSpreads: Array<[BookPage, BookPage]> = recurringPairs.map(
      ({ earlier, later, daysApart }) => [
        {
          id: createPageId(),
          layout: "1x1",
          title: group.label,
          subtitle: `${formatNeighborhood(earlier)} · ${earlier.capturedAt.slice(0, 10)}`,
          slots: [earlier.id],
        },
        {
          id: createPageId(),
          layout: "1x1",
          title: group.label,
          subtitle: `${formatNeighborhood(later)} · ${later.capturedAt.slice(0, 10)} · ${daysApart} days later`,
          slots: [later.id],
        },
      ]
    );
    platesLeft = Math.max(0, platesLeft - recurringPairs.length * 2);

    // Reserve filler slots for any pinned 2x2 pages (e.g. riders/people) before draining the normal pool,
    // so they always complete a full 2x2 when inserted toward the middle/end of the chapter.
    const deferredSpecialPages: BookPage[] = [];
    for (const extraHero of pinnedInGroup) {
      deferredSpecialPages.push({
        id: createPageId(),
        layout: "1x1",
        title: group.label,
        slots: [extraHero.id],
      });
    }
    while (grouped2x2InGroup.length > 0) {
      const batch = grouped2x2InGroup.splice(0, 4);
      if (batch.length < 4 && pool.length > 0) {
        const filler = takeAlignedBatch(
          pool,
          4 - batch.length,
          pages.length,
          options.facingAlignment
        );
        batch.push(...filler);
      }
      deferredSpecialPages.push({
        id: createPageId(),
        layout: "2x2",
        title: group.label,
        slots: batch.map((s) => s.id),
      });
      platesLeft = Math.max(0, platesLeft - batch.length);
    }

    // 2. Build normal grid pages for this chapter with deliberate editorial cadence:
    //    - Never run more than 3 consecutive 3x3 pages (mix in 4x4 typology walls,
    //      1x1 hero breathers, and 2x2 quartets while staying on page budget).
    //    - Avoid awkward half-empty 2-slot or 3-slot trailing grids.
    const normalPages: BookPage[] = [];
    let firstGridInGroup = true;
    let consecutive3x3 = 0;
    let pagesSinceBreather = 0;
    while (pool.length > 0) {
      const pagesRemaining = Math.max(
        1,
        options.targetPages - (pages.length + normalPages.length + deferredSpecialPages.length)
      );
      const currentPressure = platesLeft / pagesRemaining;
      let layout: "1x1" | "2x2" | "3x3" | "4x4" = primaryGrid;

      if (firstGridInGroup && isHeroGroup && pool.length >= 4) {
        // Open major chapters with a crisp 2x2 quartet right after the 1x1 hero.
        layout = "2x2";
      } else if (pool.length === 1 || pool.length === 2) {
        // Promote 1 or 2 trailing plates to full 1x1 plates (clean diptych, no half-empty 2x2).
        layout = "1x1";
      } else if (pool.length === 4 || pool.length === 5 || pool.length === 6 || pool.length === 8) {
        layout = "2x2";
      } else if (pool.length === 3) {
        layout = "1x1";
      } else if (pool.length === 7) {
        layout = "2x2";
      } else if (
        isHeroGroup &&
        pool.length >= 18 &&
        pagesSinceBreather >= 5 &&
        currentPressure <= 8.5
      ) {
        // Periodic 1x1 visual breather inside long chapters (paid for by 4x4 walls).
        layout = "1x1";
      } else if (
        pool.length >= 16 &&
        (currentPressure > 9.5 || (consecutive3x3 >= 3 && pool.length >= 20))
      ) {
        // Dense 4x4 typology wall breaks 3x3 monotony and frees budget for 1x1 / 2x2 breathers.
        layout = "4x4";
      } else if (consecutive3x3 >= 3 && pool.length >= 8 && currentPressure <= 7.5) {
        layout = "2x2";
      } else if (currentPressure > 5.2) {
        layout = "3x3";
      } else if (currentPressure <= 4.2) {
        layout = "2x2";
      } else {
        layout = primaryGrid;
      }

      // Never emit an underfilled 3x3 or 4x4 at the tail.
      if (layout === "4x4" && pool.length < 16) {
        layout = pool.length >= 9 ? "3x3" : pool.length >= 4 ? "2x2" : "1x1";
      } else if (layout === "3x3" && pool.length < 9) {
        layout = pool.length >= 4 ? "2x2" : "1x1";
      }

      const cap = layoutCapacity(layout);
      let batch: BundleSpecimen[];
      if (layout === "1x1" && pool.length > 2) {
        const pickedHero = pickChapterOpener(
          pool,
          group.key,
          pages.length + normalPages.length,
          options.facingAlignment
        );
        batch = pickedHero ? [pickedHero] : [];
      } else if (firstGridInGroup && isHeroGroup && layout === "2x2" && pool.length >= 4) {
        // Frontload the 4 strongest plates in the chapter onto the opening 2x2 page
        // so the first spread after the 1x1 hero never starts with weak/distant shots.
        const pageIdx = pages.length + normalPages.length;
        const preferred = options.facingAlignment
          ? desiredFacingForPage(pageIdx, options.facingAlignment)
          : null;
        const ranked = pool
          .map((s, idx) => ({
            s,
            idx,
            score:
              specimenHeroScore(s) +
              (preferred && s.taxonomy.saddleFacing === preferred ? 18 : 0),
          }))
          .sort((a, b) => b.score - a.score)
          .slice(0, 4);
        const chosenIndices = new Set(ranked.map((r) => r.idx));
        batch = ranked.map((r) => r.s);
        for (let idx = pool.length - 1; idx >= 0; idx -= 1) {
          if (chosenIndices.has(idx)) {
            pool.splice(idx, 1);
          }
        }
      } else {
        batch = takeAlignedBatch(
          pool,
          cap,
          pages.length + normalPages.length,
          options.facingAlignment
        );
      }

      normalPages.push({
        id: createPageId(),
        layout,
        title: group.label,
        slots: batch.map((s) => s.id),
      });

      if (layout === "3x3") {
        consecutive3x3 += 1;
        pagesSinceBreather += 1;
      } else if (layout === "4x4") {
        consecutive3x3 = 0;
        pagesSinceBreather += 1;
      } else if (layout === "1x1") {
        consecutive3x3 = 0;
        pagesSinceBreather = 0;
      } else {
        consecutive3x3 = 0;
        pagesSinceBreather += 1;
      }

      firstGridInGroup = false;
      platesLeft = Math.max(0, platesLeft - batch.length);
    }

    // 3. Weave recurring-combo facing diptychs (strictly on verso|recto spread boundaries)
    //    and deferred special pages (extra pinned 1x1 heroes + pinned 2x2 groups)
    //    into the middle/latter half of the chapter, then re-align normal grid pages.
    if (deferredSpecialPages.length === 0 && diptychSpreads.length === 0) {
      pages.push(...normalPages);
    } else if (normalPages.length === 0) {
      for (const [verso, recto] of diptychSpreads) pages.push(verso, recto);
      pages.push(...deferredSpecialPages);
    } else {
      const startIdx = Math.max(1, Math.floor(normalPages.length * 0.55));
      const endIdx = Math.max(startIdx, Math.floor(normalPages.length * 0.88));
      const insertAt = new Map<number, BookPage[]>();
      deferredSpecialPages.forEach((sp, idx) => {
        const ratio =
          deferredSpecialPages.length === 1
            ? 0.5
            : idx / (deferredSpecialPages.length - 1);
        const pos = Math.min(
          normalPages.length,
          Math.round(startIdx + ratio * (endIdx - startIdx))
        );
        const list = insertAt.get(pos) ?? [];
        list.push(sp);
        insertAt.set(pos, list);
      });
      const chapterStartIndex = pages.length;
      const woven: Array<{ page: BookPage; isNormal: boolean }> = [];
      for (let i = 0; i <= normalPages.length; i += 1) {
        const specials = insertAt.get(i);
        if (specials) {
          for (const sp of specials) woven.push({ page: sp, isNormal: false });
        }
        if (i < normalPages.length) {
          woven.push({ page: normalPages[i], isNormal: true });
        }
      }

      // Splice each recurring-combo diptych at a verso index so the pair faces across the gutter.
      diptychSpreads.forEach(([versoPage, rectoPage], dIdx) => {
        const targetFraction =
          diptychSpreads.length === 1 ? 0.45 : dIdx === 0 ? 0.32 : 0.68;
        let pos = Math.max(
          1,
          Math.min(woven.length, Math.round(woven.length * targetFraction))
        );
        // Ensure (chapterStartIndex + pos) is odd (verso = left-hand page).
        if ((chapterStartIndex + pos) % 2 === 0) {
          pos = pos < woven.length ? pos + 1 : Math.max(0, pos - 1);
        }
        woven.splice(
          pos,
          0,
          { page: versoPage, isNormal: false },
          { page: rectoPage, isNormal: false }
        );
      });

      if (
        options.facingAlignment === "gutter" ||
        options.facingAlignment === "outward"
      ) {
        const specimenMap = new Map<string, BundleSpecimen>();
        for (const s of group.items) specimenMap.set(s.id, s);
        const normalPool: BundleSpecimen[] = [];
        for (const entry of woven) {
          if (!entry.isNormal) continue;
          for (const id of entry.page.slots) {
            const spec = specimenMap.get(id);
            if (spec) normalPool.push(spec);
          }
        }
        woven.forEach((entry, offset) => {
          if (!entry.isNormal) return;
          const cap = entry.page.slots.length;
          const batch = takeAlignedBatch(
            normalPool,
            cap,
            chapterStartIndex + offset,
            options.facingAlignment
          );
          entry.page.slots = batch.map((s) => s.id);
        });
      }

      for (const entry of woven) {
        pages.push(entry.page);
      }
    }

    if (closingHero) {
      pages.push({
        id: createPageId(),
        layout: "1x1",
        title: group.label,
        slots: [closingHero.id],
      });
    }
  }

  pages.push(colophonPage);

  return {
    schemaVersion: 1,
    plannerVersion: CURRENT_PLANNER_VERSION,
    updatedAt: new Date().toISOString(),
    title: "Dry Amsterdam",
    coverSpecimenId: options.coverSpecimenId ?? null,
    targetPages: options.targetPages,
    grouping: options.grouping,
    preset: options.preset,
    facingAlignment: options.facingAlignment,
    scaleMatching: options.scaleMatching,
    separateNightSection: Boolean(options.separateNightSection),
    pages,
    pinnedHeroIds: [...pinnedHeroSet],
    pinned2x2Ids: [...pinned2x2Set],
    excludedIds: [...excludedSet],
    customTexts,
  };
}

/**
 * Counts empty slots on grid pages (2x2, 3x3, 4x4) that have at least one plate.
 */
export function countGridBlanks(pages: BookPage[]): number {
  let blanks = 0;
  for (const p of pages) {
    const cap = layoutCapacity(p.layout);
    if (cap > 1 && p.slots.length > 0 && p.slots.length < cap) {
      blanks += cap - p.slots.length;
    }
  }
  return blanks;
}

/**
 * Fills blank slots on partially filled grid pages by pulling sequential plates
 * forward from later grid pages (preferring the same chapter, matching
 * verso/recto saddle facing, and closest relative bag scale), then removes any
 * grid pages emptied by reflow.
 */
export function reflowAndFillBlanks(
  pages: BookPage[],
  specimenById: Map<string, BundleSpecimen>,
  alignment: FacingAlignment,
  lockedPageIds?: Set<string>,
  scaleMatching: ScaleMatching = "cluster"
): BookPage[] {
  const next = pages.map((p) => ({ ...p, slots: [...p.slots] }));

  for (let i = 0; i < next.length; i += 1) {
    const page = next[i];
    const cap = layoutCapacity(page.layout);
    if (cap <= 1 || lockedPageIds?.has(page.id)) continue;
    if (page.slots.length === 0 || page.slots.length >= cap) continue;

    const desired =
      alignment === "gutter" || alignment === "outward"
        ? desiredFacingForPage(i, alignment)
        : null;
    const existingScales = page.slots
      .map((id) => specimenById.get(id))
      .filter((s): s is BundleSpecimen => Boolean(s))
      .map(subjectScale);
    const avgScale =
      existingScales.length > 0
        ? existingScales.reduce((a, b) => a + b, 0) / existingScales.length
        : null;

    while (page.slots.length < cap) {
      let bestDonor: { pageIdx: number; slotIdx: number; score: number } | null =
        null;

      for (let j = i + 1; j < next.length; j += 1) {
        const donor = next[j];
        if (lockedPageIds?.has(donor.id)) continue;
        if (layoutCapacity(donor.layout) <= 1 || donor.slots.length === 0) {
          continue;
        }
        // Never leak plates across chapter boundaries (e.g. pulling Jumbo into Albert Heijn).
        if (page.title && donor.title !== page.title) {
          continue;
        }
        const sameChapter = true;

        for (let sIdx = 0; sIdx < donor.slots.length; sIdx += 1) {
          const spec = specimenById.get(donor.slots[sIdx]);
          const facing = spec?.taxonomy.saddleFacing;
          const matchesFacing = desired !== null && facing === desired;
          const isNeutral = facing !== "left" && facing !== "right";
          const scaleBonus =
            scaleMatching !== "off" && avgScale !== null && spec
              ? (1 - Math.abs(subjectScale(spec) - avgScale)) * 80
              : 0;

          const score =
            (sameChapter ? 1000 : 0) +
            (matchesFacing ? 100 : isNeutral ? 40 : 0) +
            scaleBonus -
            (j - i) * 2;

          if (!bestDonor || score > bestDonor.score) {
            bestDonor = { pageIdx: j, slotIdx: sIdx, score };
          }
        }
      }

      if (!bestDonor) break;
      const [pulledId] = next[bestDonor.pageIdx].slots.splice(
        bestDonor.slotIdx,
        1
      );
      if (pulledId) {
        page.slots.push(pulledId);
      }
    }
  }

  // Collapse grid pages that became completely empty during reflow.
  return next.filter((p) => {
    const cap = layoutCapacity(p.layout);
    if (cap > 1 && p.slots.length === 0 && !lockedPageIds?.has(p.id)) {
      return false;
    }
    return true;
  });
}

export function changePageLayout(
  pages: BookPage[],
  pageIndex: number,
  newLayout: PageLayout
): BookPage[] {
  const target = pages[pageIndex];
  if (!target || target.layout === newLayout) return pages;

  const cap = layoutCapacity(newLayout);
  const kept = target.slots.slice(0, cap);
  const overflow = target.slots.slice(cap);

  const updatedPage: BookPage = {
    ...target,
    layout: newLayout,
    title:
      newLayout === "section"
        ? target.title || "Chapter"
        : newLayout === "blank"
          ? undefined
          : target.title,
    slots: kept,
  };

  const nextPages = [...pages];
  nextPages[pageIndex] = updatedPage;

  if (overflow.length > 0) {
    const overflowLayout: PageLayout =
      overflow.length === 1
        ? "1x1"
        : overflow.length <= 4
          ? "2x2"
          : overflow.length <= 9
            ? "3x3"
            : "4x4";
    const overflowCap = layoutCapacity(overflowLayout);
    const inserted: BookPage[] = [];
    for (let i = 0; i < overflow.length; i += overflowCap) {
      inserted.push({
        id: createPageId(),
        layout: overflowLayout,
        title: target.title,
        slots: overflow.slice(i, i + overflowCap),
      });
    }
    nextPages.splice(pageIndex + 1, 0, ...inserted);
  }

  return nextPages;
}

function csvCell(value: string | number | boolean | null | undefined): string {
  const str = value == null ? "" : String(value);
  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

export function exportInDesignCsv(
  plan: BookPlan,
  specimenById: Map<string, BundleSpecimen>,
  taxonomy: TaxonomyCatalog
): string {
  const header = [
    "page",
    "spread",
    "side",
    "layout",
    "slot",
    "chapter",
    "slug",
    "id",
    "capturedDate",
    "neighborhood",
    "bagOrigin",
    "bagColor",
    "bikeBrand",
    "saddleFacing",
    "belowResolutionFloor",
    "effectiveLongEdgePx",
  ];

  const rows: string[] = [header.join(",")];

  plan.pages.forEach((page, index) => {
    const pageNumber = index + 1;
    // Page 1 is right-hand (recto), then pairs (2-3, 4-5, ...).
    const spread = pageNumber === 1 ? 1 : Math.floor(pageNumber / 2) + 1;
    const side = pageNumber % 2 === 1 ? "recto" : "verso";

    if (page.slots.length === 0) {
      rows.push(
        [
          pageNumber,
          spread,
          side,
          page.layout,
          0,
          page.title || "",
          "",
          "",
          "",
          "",
          "",
          "",
          "",
          "",
          "",
          "",
        ]
          .map(csvCell)
          .join(",")
      );
      return;
    }

    page.slots.forEach((specimenId, slotIndex) => {
      const s = specimenById.get(specimenId);
      if (!s) return;
      rows.push(
        [
          pageNumber,
          spread,
          side,
          page.layout,
          slotIndex + 1,
          page.title || "",
          s.slug,
          s.id,
          s.capturedAt.slice(0, 10),
          formatNeighborhood(s),
          s.taxonomy.bagOrigin
            ? labelFor(s.taxonomy.bagOrigin, taxonomy.bagOrigin)
            : "",
          s.taxonomy.bagColor
            ? labelFor(s.taxonomy.bagColor, taxonomy.bagColor)
            : "",
          s.taxonomy.bikeBrand
            ? labelFor(s.taxonomy.bikeBrand, taxonomy.bikeBrand)
            : "",
          s.taxonomy.saddleFacing || "",
          s.framing.belowResolutionFloor,
          s.framing.effectiveLongEdgePx,
        ]
          .map(csvCell)
          .join(",")
      );
    });
  });

  return rows.join("\n") + "\n";
}

/**
 * Upgrades an older saved BookPlan so its front matter has:
 * - monochrome data-map frontispiece (p. 3)
 * - facing EN/NL street essay signed once (pp. 4-5)
 * - 2-spread (4-page) illustrated "How the model works" visual essay (pp. 6-9)
 * - full-color map, field index, and distributions (pp. 10-12)
 */
export function ensureBilingualFrontMatter(plan: BookPlan): BookPlan {
  const hasNlStreet = plan.pages.some((p) => p.slotKey === "essay-street-nl");
  const hasMethod2 = plan.pages.some((p) => p.slotKey === "essay-method-2-nl");
  const hasFrontispiece = plan.pages.some(
    (p) => p.slotKey === "map-frontispiece"
  );
  const streetNeedsRefresh = plan.pages.some(
    (p) =>
      p.slotKey === "essay-street" &&
      (Boolean(p.subtitle) ||
        !p.body ||
        !p.body.includes("centaur project") ||
        !p.body.includes("did not rain at all"))
  );

  if (hasNlStreet && hasMethod2 && hasFrontispiece && !streetNeedsRefresh) {
    return plan;
  }

  const hasEnStreet = plan.pages.some((p) => p.slotKey === "essay-street");
  const hasAnyMethod = plan.pages.some(
    (p) =>
      p.slotKey === "essay-method" ||
      p.slotKey === "essay-method-1"
  );
  if (!hasEnStreet && !hasAnyMethod) {
    return plan;
  }

  const nextPages: BookPage[] = [];
  let frontispiecePlaced = hasFrontispiece;
  let methodInserted = false;

  for (let i = 0; i < plan.pages.length; i += 1) {
    const p = plan.pages[i];

    // Place a silent monochrome data-map frontispiece on p.3 (recto) right after blank inside
    // cover so p.4-5, p.6-7, and p.8-9 are facing EN/NL spreads.
    if (
      !frontispiecePlaced &&
      p.slotKey === "essay-street" &&
      nextPages.length === 2
    ) {
      nextPages.push({
        id: createPageId(),
        slotKey: "map-frontispiece",
        layout: "map",
        slots: [],
      });
      frontispiecePlaced = true;
    }

    if (p.slotKey === "map" && p.title === "Where I spend my days") {
      nextPages.push({
        ...p,
        title: "Where I spend my days / Waar ik mijn dagen doorbreng",
        subtitle: "Amsterdam, 10 m grid / 10 m raster",
      });
      continue;
    }

    if (p.slotKey === "essay-street") {
      const upgradedBody =
        !p.body ||
        p.body.includes("days after I moved back to Amsterdam") ||
        p.body.includes("Living in town, I see them every day") ||
        p.body.includes("photographed after dark")
          ? DEFAULT_ESSAY_BODY
          : p.body;
      nextPages.push({ ...p, subtitle: "", body: upgradedBody });
      if (!hasNlStreet) {
        nextPages.push({
          id: createPageId(),
          slotKey: "essay-street-nl",
          layout: "essay",
          title: "Notitie van de straat",
          subtitle: "Michell Zappa, Amsterdam",
          body: DEFAULT_ESSAY_BODY_NL,
          slots: [],
        });
      }
      continue;
    }

    if (p.slotKey === "essay-street-nl") {
      const upgradedNl =
        !p.body || p.body.includes("na zonsondergang")
          ? DEFAULT_ESSAY_BODY_NL
          : p.body;
      nextPages.push({
        ...p,
        subtitle: p.subtitle || "Michell Zappa, Amsterdam",
        body: upgradedNl,
      });
      continue;
    }

    // Upgrade legacy single-spread essay-method (+ separate process page) into the
    // 2-spread (4-page) illustrated "How the model works" visual essay.
    if (p.slotKey === "essay-method" || p.slotKey === "essay-method-1") {
      if (!methodInserted) {
        nextPages.push(
          {
            id: createPageId(),
            slotKey: "essay-method-1",
            layout: "essay",
            title: "How the model works",
            subtitle: "I · Centaur loop & signals",
            body: DEFAULT_METHOD_1_BODY,
            slots: [],
          },
          {
            id: createPageId(),
            slotKey: "essay-method-1-nl",
            layout: "essay",
            title: "Hoe het model werkt",
            subtitle: "I · Centaur-loop & signalen",
            body: DEFAULT_METHOD_1_BODY_NL,
            slots: [],
          },
          {
            id: createPageId(),
            slotKey: "essay-method-2",
            layout: "essay",
            title: "Similarity & separation",
            subtitle: "II · Embeddings & colour vs. brand",
            body: DEFAULT_METHOD_2_BODY,
            slots: [],
          },
          {
            id: createPageId(),
            slotKey: "essay-method-2-nl",
            layout: "essay",
            title: "Gelijkenis & scheiding",
            subtitle: "II · Embeddings & paginaritme",
            body: DEFAULT_METHOD_2_BODY_NL,
            slots: [],
          }
        );
        methodInserted = true;
      }
      continue;
    }

    if (
      p.slotKey === "essay-method-nl" ||
      p.slotKey === "essay-method-1-nl" ||
      p.slotKey === "essay-method-2" ||
      p.slotKey === "essay-method-2-nl" ||
      p.slotKey === "process"
    ) {
      // Absorbed into the 4-page illustrated method sequence above.
      continue;
    }

    if (p.slotKey === "stats" && p.title === "Field index") {
      nextPages.push({
        ...p,
        title: "Field index / Veldindex",
      });
      continue;
    }

    if (p.slotKey === "distributions" && p.title === "Distributions & vision map") {
      nextPages.push({
        ...p,
        title: "Distributions & vision map / Verdelingen & beeldkaart",
        subtitle: "Color, posture & 2D similarity / Kleur, stand & 2D-gelijkenis",
      });
      continue;
    }

    if (p.slotKey === "colophon" && p.title === "Colophon") {
      nextPages.push({
        ...p,
        title: "Colophon / Colofon",
        body: DEFAULT_COLOPHON_BODY,
      });
      continue;
    }

    nextPages.push(p);
  }

  return {
    ...plan,
    pages: nextPages,
  };
}

export function parseBookPlanJson(raw: string): BookPlan | null {
  try {
    const parsed = JSON.parse(raw) as Partial<BookPlan>;
    if (parsed.schemaVersion !== 1 || !Array.isArray(parsed.pages)) {
      return null;
    }
    const validLayouts = new Set<PageLayout>([
      "1x1",
      "2x2",
      "3x3",
      "4x4",
      "section",
      "blank",
      "essay",
      "process",
      "map",
      "stats",
      "distributions",
      "colophon",
    ]);
    const pages: BookPage[] = parsed.pages
      .filter(
        (p): p is BookPage =>
          Boolean(p) &&
          typeof p.id === "string" &&
          validLayouts.has(p.layout) &&
          Array.isArray(p.slots)
      )
      .map((p) => ({
        id: p.id,
        slotKey: typeof p.slotKey === "string" ? p.slotKey : undefined,
        layout: p.layout,
        title: typeof p.title === "string" ? p.title : undefined,
        subtitle: typeof p.subtitle === "string" ? p.subtitle : undefined,
        body: typeof p.body === "string" ? p.body : undefined,
        slots: p.slots.filter((id): id is string => typeof id === "string"),
      }));

    return {
      schemaVersion: 1,
      plannerVersion:
        typeof parsed.plannerVersion === "number"
          ? parsed.plannerVersion
          : undefined,
      updatedAt:
        typeof parsed.updatedAt === "string"
          ? parsed.updatedAt
          : new Date().toISOString(),
      title: typeof parsed.title === "string" ? parsed.title : "Dry Amsterdam",
      coverSpecimenId:
        typeof parsed.coverSpecimenId === "string"
          ? parsed.coverSpecimenId
          : null,
      targetPages:
        typeof parsed.targetPages === "number" && parsed.targetPages > 0
          ? parsed.targetPages
          : 100,
      grouping: (parsed.grouping as BookGrouping) || "bagOrigin",
      preset: (parsed.preset as DensityPreset) || "editorial100",
      facingAlignment: (parsed.facingAlignment as FacingAlignment) || "gutter",
      scaleMatching: (parsed.scaleMatching as ScaleMatching) || "cluster",
      separateNightSection: Boolean(parsed.separateNightSection),
      pages,
      pinnedHeroIds: Array.isArray(parsed.pinnedHeroIds)
        ? parsed.pinnedHeroIds.filter((id): id is string => typeof id === "string")
        : [],
      pinned2x2Ids: Array.isArray(parsed.pinned2x2Ids)
        ? parsed.pinned2x2Ids.filter((id): id is string => typeof id === "string")
        : [],
      excludedIds: Array.isArray(parsed.excludedIds)
        ? parsed.excludedIds.filter((id): id is string => typeof id === "string")
        : [],
      customTexts:
        parsed.customTexts && typeof parsed.customTexts === "object"
          ? parsed.customTexts
          : undefined,
    };
  } catch {
    return null;
  }
}
