import { formatNeighborhood, labelFor, timeOfDayFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import { type WeatherDataset, rainBucketFor } from "@/lib/weather";

export type StudioSortMode = "strongest" | "newest" | "color" | "shuffle";
export type StudioWeatherFilter = "" | "dry" | "rainy";

export interface StudioFilterState {
  bagOrigin: string;
  bagColor: string;
  bikeBrand: string;
  bikeState: string;
  saddleFacing: string;
  timeOfDay: string;
  weather: StudioWeatherFilter;
  highResOnly: boolean;
  sort: StudioSortMode;
  seed: number;
}

export const DEFAULT_STUDIO_FILTER: StudioFilterState = {
  bagOrigin: "",
  bagColor: "",
  bikeBrand: "",
  bikeState: "",
  saddleFacing: "",
  timeOfDay: "",
  weather: "",
  highResOnly: true,
  sort: "strongest",
  seed: 1,
};

export interface StudioThemePreset {
  id: string;
  label: string;
  caption: string;
  reelHeadline: string;
  reelSubline: string;
  layout: "1x1" | "2x2" | "3x3" | "4x4";
  filter: Partial<StudioFilterState>;
}

export const STUDIO_THEMES: StudioThemePreset[] = [
  {
    id: "vanmoof-ah-left",
    label: "9 VanMoofs · Appie ←",
    caption: "9 VanMoofs with Albert Heijn bags, facing left · Vol. I",
    reelHeadline: "VanMoofs in Albert Heijn blue.",
    reelSubline: "All facing left across Amsterdam.",
    layout: "3x3",
    filter: {
      bagOrigin: "albert-heijn",
      bikeBrand: "vanmoof",
      saddleFacing: "left",
      sort: "strongest",
    },
  },
  {
    id: "vanmoof-ah-right",
    label: "9 VanMoofs · Appie →",
    caption: "9 VanMoofs with Albert Heijn bags, facing right · Vol. I",
    reelHeadline: "VanMoofs in Albert Heijn blue.",
    reelSubline: "All facing right across Amsterdam.",
    layout: "3x3",
    filter: {
      bagOrigin: "albert-heijn",
      bikeBrand: "vanmoof",
      saddleFacing: "right",
      sort: "strongest",
    },
  },
  {
    id: "jumbo",
    label: "9 Jumbo yellow",
    caption: "9 Jumbo bags in Amsterdam · Vol. I",
    reelHeadline: "Jumbo yellow on Amsterdam saddles.",
    reelSubline: "The second most common supermarket bag.",
    layout: "3x3",
    filter: { bagOrigin: "jumbo", sort: "strongest" },
  },
  {
    id: "lidl",
    label: "4 Lidl",
    caption: "4 Lidl bags in Amsterdam · Vol. I",
    reelHeadline: "Lidl bags in the wild.",
    reelSubline: "Photographed on foot in Amsterdam.",
    layout: "2x2",
    filter: { bagOrigin: "lidl", sort: "strongest" },
  },
  {
    id: "dirk",
    label: "4 Dirk red",
    caption: "4 Dirk bags in Amsterdam · Vol. I",
    reelHeadline: "Dirk red on dry saddles.",
    reelSubline: "Photographed on foot in Amsterdam.",
    layout: "2x2",
    filter: { bagOrigin: "dirk", sort: "strongest" },
  },
  {
    id: "dry-days",
    label: "9 Dry days",
    caption: "9 bikes photographed on dry days · Vol. I",
    reelHeadline: "Shot on completely dry days.",
    reelSubline: "43% of all sightings had zero rain.",
    layout: "3x3",
    filter: { weather: "dry", sort: "strongest" },
  },
  {
    id: "night",
    label: "4 After dark",
    caption: "4 sightings after dark · Vol. I",
    reelHeadline: "Amsterdam saddles after dark.",
    reelSubline: "Night sightings from Volume I.",
    layout: "2x2",
    filter: { timeOfDay: "night", sort: "strongest" },
  },
  {
    id: "riders",
    label: "4 Riders",
    caption: "4 riders on plastic-wrapped saddles · Vol. I",
    reelHeadline: "Ridden with the bag still on.",
    reelSubline: "Dry Amsterdam · Volume I.",
    layout: "2x2",
    filter: { bikeState: "mounted", sort: "strongest" },
  },
  {
    id: "spectrum",
    label: "16 Colour spectrum",
    caption: "16 bags by colour spectrum · Vol. I",
    reelHeadline: "592 e-bikes in Amsterdam.",
    reelSubline: "Sorted by colour and local Apple Vision.",
    layout: "4x4",
    filter: { sort: "color" },
  },
];

export function studioSharpnessScore(s: BundleSpecimen): number {
  let score = 0;
  if (!s.framing.belowResolutionFloor) score += 1200;
  score += Math.min(400, Math.round(s.framing.effectiveLongEdgePx / 10));
  const zoom = s.camera.digitalZoomRatio ?? 1;
  if (zoom > 1.2) score -= Math.round((zoom - 1.2) * 220);
  if (s.ml?.bagOriginSource === "human") score += 200;
  if (s.taxonomy.bagOrigin) score += 80;
  if (s.taxonomy.bikeBrand) score += 40;
  return score;
}

export function hexHueSort(hex: string | null | undefined): number {
  if (!hex || !/^#[0-9a-fA-F]{6}$/.test(hex)) return 999;
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const d = max - min;
  if (d < 0.08) return 400 + Math.round(max * 100);
  let h = 0;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return Math.round(h * 360);
}

function seededHash(id: string, seed: number): number {
  let h = 2166136261 ^ seed;
  for (let i = 0; i < id.length; i += 1) {
    h ^= id.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

export function filterAndSortStudioSpecimens(
  specimens: BundleSpecimen[],
  filter: StudioFilterState,
  weatherDataset: WeatherDataset | null
): BundleSpecimen[] {
  const filtered = specimens.filter((s) => {
    if (filter.highResOnly && s.framing.belowResolutionFloor) return false;
    if (filter.bagOrigin) {
      const origin = s.taxonomy.bagOrigin || "__unlabeled__";
      if (origin !== filter.bagOrigin) return false;
    }
    if (filter.bagColor && s.taxonomy.bagColor !== filter.bagColor) return false;
    if (filter.bikeBrand && s.taxonomy.bikeBrand !== filter.bikeBrand) return false;
    if (filter.bikeState && s.taxonomy.bikeState !== filter.bikeState) return false;
    if (filter.saddleFacing && s.taxonomy.saddleFacing !== filter.saddleFacing) {
      return false;
    }
    if (filter.timeOfDay && timeOfDayFor(s.capturedAt) !== filter.timeOfDay) {
      return false;
    }
    if (filter.weather && weatherDataset) {
      const dayEntry = weatherDataset.days[s.capturedAt.slice(0, 10)];
      if (!dayEntry) return false;
      const bucket = rainBucketFor(dayEntry.mm);
      if (filter.weather === "dry" && bucket !== "dry") return false;
      if (filter.weather === "rainy" && bucket !== "light" && bucket !== "wet") {
        return false;
      }
    }
    return true;
  });

  const sorted = [...filtered];
  if (filter.sort === "strongest") {
    sorted.sort(
      (a, b) =>
        studioSharpnessScore(b) - studioSharpnessScore(a) ||
        b.capturedAt.localeCompare(a.capturedAt)
    );
  } else if (filter.sort === "newest") {
    sorted.sort((a, b) => b.capturedAt.localeCompare(a.capturedAt));
  } else if (filter.sort === "color") {
    sorted.sort(
      (a, b) =>
        hexHueSort(a.ml?.dominantColorHex) - hexHueSort(b.ml?.dominantColorHex) ||
        studioSharpnessScore(b) - studioSharpnessScore(a)
    );
  } else if (filter.sort === "shuffle") {
    sorted.sort(
      (a, b) => seededHash(a.id, filter.seed) - seededHash(b.id, filter.seed)
    );
  }

  return sorted;
}

export function loadCanvasImage(src: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.crossOrigin = "anonymous";
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error(`Failed to load ${src}`));
    img.src = src;
  });
}

/** Draws an image cover-cropped cleanly into (dx, dy, dw, dh). */
export function drawCoverImage(
  ctx: CanvasRenderingContext2D,
  img: HTMLImageElement,
  dx: number,
  dy: number,
  dw: number,
  dh: number
) {
  const sw = img.naturalWidth || img.width;
  const sh = img.naturalHeight || img.height;
  if (!sw || !sh) return;
  const targetRatio = dw / dh;
  const srcRatio = sw / sh;
  let sx = 0;
  let sy = 0;
  let cw = sw;
  let ch = sh;
  if (srcRatio > targetRatio) {
    cw = sh * targetRatio;
    sx = (sw - cw) / 2;
  } else {
    ch = sw / targetRatio;
    sy = (sh - ch) / 2;
  }
  ctx.drawImage(img, sx, sy, cw, ch, dx, dy, dw, dh);
}

/**
 * Generates deadpan, Swiss-archive Instagram captions directly from the active
 * plates, filter state, neighborhoods, date span, and historical weather.
 */
export function generateInstagramCaption(
  plates: BundleSpecimen[],
  filter: StudioFilterState,
  taxonomy: TaxonomyCatalog,
  weatherDataset: WeatherDataset | null,
  variant = 0
): string {
  if (plates.length === 0) return "";

  const n = plates.length;
  const originLabel =
    filter.bagOrigin && filter.bagOrigin !== "__unlabeled__"
      ? labelFor(filter.bagOrigin, taxonomy.bagOrigin)
      : null;
  const colorLabel = filter.bagColor
    ? labelFor(filter.bagColor, taxonomy.bagColor).toLowerCase()
    : null;
  const brandLabel = filter.bikeBrand
    ? labelFor(filter.bikeBrand, taxonomy.bikeBrand)
    : null;
  const facingPhrase =
    filter.saddleFacing === "left"
      ? "all facing left"
      : filter.saddleFacing === "right"
        ? "all facing right"
        : null;
  const facingNl =
    filter.saddleFacing === "left"
      ? "allemaal naar links"
      : filter.saddleFacing === "right"
        ? "allemaal naar rechts"
        : null;

  // Top neighborhoods represented in these exact plates
  const hoodCounts = new Map<string, number>();
  for (const p of plates) {
    const h = formatNeighborhood(p);
    if (h && h !== "Amsterdam") {
      hoodCounts.set(h, (hoodCounts.get(h) || 0) + 1);
    }
  }
  const topHoods = [...hoodCounts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 3)
    .map(([h]) => h);
  const hoodList =
    topHoods.length >= 2
      ? `${topHoods.slice(0, -1).join(", ")} and ${topHoods[topHoods.length - 1]}`
      : topHoods[0] || "Amsterdam";

  // Date span of these plates
  const years = plates
    .map((p) => p.capturedAt.slice(0, 4))
    .filter((y) => y.length === 4)
    .sort();
  const yearSpan =
    years.length > 0
      ? years[0] === years[years.length - 1]
        ? years[0]
        : `${years[0]}-${years[years.length - 1]}`
      : "2024-2026";

  // Dry-day count for these exact plates
  let dryCount = 0;
  let weatherMatched = 0;
  if (weatherDataset) {
    for (const p of plates) {
      const entry = weatherDataset.days[p.capturedAt.slice(0, 10)];
      if (!entry) continue;
      weatherMatched += 1;
      if (rainBucketFor(entry.mm) === "dry") dryCount += 1;
    }
  }

  // Build subject noun phrase
  const bikeWord = brandLabel ? `${brandLabel}s` : "e-bikes";
  const bagDesc = [colorLabel, originLabel].filter(Boolean).join(" ");
  let subject = `${n} ${bikeWord}`;
  if (filter.bikeState === "mounted") {
    subject = `${n} riders on plastic-wrapped saddles`;
  } else if (bagDesc) {
    subject = `${n} ${bikeWord} with ${bagDesc} bags`;
  } else if (filter.weather === "dry") {
    subject = `${n} covered saddles photographed on dry days`;
  } else if (filter.timeOfDay === "night") {
    subject = `${n} covered saddles after dark`;
  }
  if (facingPhrase) subject += `, ${facingPhrase}`;

  const dryNote =
    weatherMatched > 0 && dryCount > 0
      ? `${dryCount} of ${weatherMatched} photographed on days with no rain.`
      : null;

  const specLine = [
    `${String(n).padStart(2, "0")} plates`,
    originLabel || (colorLabel ? `${colorLabel} plastic` : null),
    brandLabel,
    filter.saddleFacing ? `facing ${filter.saddleFacing}` : null,
    filter.weather === "dry" ? "dry days" : null,
    filter.timeOfDay === "night" ? "night" : null,
  ]
    .filter(Boolean)
    .join(" · ");

  const nlSubject = [
    `${n}x`,
    originLabel || (colorLabel ? `${colorLabel} tasje` : "zadelhoes"),
    brandLabel ? `op ${brandLabel}` : "in Amsterdam",
    facingNl,
  ]
    .filter(Boolean)
    .join(" ");

  const options = [
    // 0: Deadpan observational
    [
      `${subject}.`,
      `Photographed on foot in ${hoodList} (${yearSpan}).`,
      "",
      "dry.amsterdam",
    ].join("\n"),
    // 1: Swiss catalog index
    [
      specLine,
      topHoods.length > 0 ? topHoods.join(" / ") : "Amsterdam",
      dryNote || `Volume I (${yearSpan})`,
      "",
      "dry.amsterdam",
    ].join("\n"),
    // 2: Dry-day punchline
    [
      `${subject}.`,
      dryNote ||
        `Part of an ongoing street archive of plastic bags on Amsterdam e-bike saddles (${yearSpan}).`,
      "",
      "dry.amsterdam/print",
    ].join("\n"),
    // 3: Dutch
    [
      `${nlSubject}.`,
      topHoods.length > 0
        ? `Gefotografeerd te voet in ${topHoods.join(", ")} (${yearSpan}).`
        : `Gefotografeerd te voet in Amsterdam (${yearSpan}).`,
      "",
      "dry.amsterdam/nl",
    ].join("\n"),
  ];

  const idx = ((variant % options.length) + options.length) % options.length;
  return options[idx];
}
