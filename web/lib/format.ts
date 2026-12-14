import {
  type Locale,
  getUiCopy,
  translateTaxonomyLabel,
} from "./i18n";
import type {
  BundleSpecimen,
  TaxonomyCatalog,
  TaxonomyOption,
} from "./schema";

export type TimeOfDayBucket = "morning" | "afternoon" | "evening" | "night";

export const TIME_OF_DAY_OPTIONS: TaxonomyOption[] = [
  { id: "morning", label: "Morning" },
  { id: "afternoon", label: "Afternoon" },
  { id: "evening", label: "Evening" },
  { id: "night", label: "Night" },
];

export const BIKE_STATE_FALLBACK_OPTIONS: TaxonomyOption[] = [
  { id: "parked", label: "Parked" },
  { id: "mounted", label: "Mounted" },
];

export const SADDLE_FACING_FALLBACK_OPTIONS: TaxonomyOption[] = [
  { id: "left", label: "Left" },
  { id: "right", label: "Right" },
];

const amsterdamHourFormatter = new Intl.DateTimeFormat("en-GB", {
  hour: "numeric",
  hour12: false,
  timeZone: "Europe/Amsterdam",
});

const amsterdamClockFormatter = new Intl.DateTimeFormat("en-GB", {
  hour: "2-digit",
  minute: "2-digit",
  hourCycle: "h23",
  timeZone: "Europe/Amsterdam",
});

/** 24-hour HH:MM in Amsterdam time, or null for an invalid timestamp. */
export function formatAmsterdamTime(capturedAt: string): string | null {
  const date = new Date(capturedAt);
  if (Number.isNaN(date.getTime())) return null;
  return amsterdamClockFormatter.format(date);
}

export function timeOfDayFor(capturedAt: string): TimeOfDayBucket | null {
  const date = new Date(capturedAt);
  if (Number.isNaN(date.getTime())) return null;
  const hour = Number(amsterdamHourFormatter.format(date)) % 24;
  if (Number.isNaN(hour)) return null;
  if (hour >= 6 && hour < 12) return "morning";
  if (hour >= 12 && hour < 18) return "afternoon";
  if (hour >= 18 && hour < 22) return "evening";
  return "night";
}

export function publicSpecimenKey(
  specimen: Pick<BundleSpecimen, "id" | "slug">
): string {
  const hex = specimen.id.toLowerCase().replace(/[^a-f0-9]/g, "");
  return hex.length >= 8 ? hex.slice(0, 8) : specimen.slug;
}

export function formatTaxonomySummary(
  specimen: BundleSpecimen,
  taxonomy: TaxonomyCatalog,
  separator = " / ",
  locale: Locale = "en"
): string | null {
  const originRaw = specimen.taxonomy.bagOrigin?.trim();
  const brandRaw = specimen.taxonomy.bikeBrand?.trim();
  const parts: string[] = [];
  if (originRaw) {
    parts.push(labelFor(originRaw, taxonomy.bagOrigin, locale));
  }
  if (brandRaw) {
    parts.push(labelFor(brandRaw, taxonomy.bikeBrand, locale));
  }
  return parts.length > 0 ? parts.join(separator) : null;
}

export function formatSpecimenAlt(
  specimen: BundleSpecimen,
  taxonomy: TaxonomyCatalog,
  locale: Locale = "en"
): string {
  const place = formatNeighborhood(specimen, locale);
  const originRaw = specimen.taxonomy.bagOrigin?.trim();
  const brandRaw = specimen.taxonomy.bikeBrand?.trim();
  const origin = originRaw ? labelFor(originRaw, taxonomy.bagOrigin, locale) : null;
  const brand = brandRaw ? labelFor(brandRaw, taxonomy.bikeBrand, locale) : null;

  if (locale === "nl") {
    if (origin && brand) {
      return `${origin}-tasje op een ${brand} elektrische fiets in ${place}`;
    }
    if (origin) {
      return `${origin}-tasje op een elektrische fiets in ${place}`;
    }
    if (brand) {
      return `Bedekt zadel van een ${brand} elektrische fiets in ${place}`;
    }
    return `Bedekt zadel van een elektrische fiets in ${place}`;
  }

  if (origin && brand) {
    return `${origin} bag on ${brand} electric bike in ${place}`;
  }
  if (origin) {
    return `${origin} bag on electric bike in ${place}`;
  }
  if (brand) {
    return `Covered ${brand} electric bike saddle in ${place}`;
  }
  return `Covered electric bike saddle in ${place}`;
}

export function sortSpecimensNewest(
  specimens: BundleSpecimen[]
): BundleSpecimen[] {
  return [...specimens].sort((a, b) => {
    const byDate = b.capturedAt.localeCompare(a.capturedAt);
    return byDate !== 0 ? byDate : a.id.localeCompare(b.id);
  });
}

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
  byBagColor: CountEntry[];
  byCameraProfile: CountEntry[];
  byWijk: CountEntry[];
}

export function formatTagWithSource(
  value: string | null | undefined,
  options: TaxonomyOption[],
  source: "human" | "model" | null | undefined,
  confidence?: number | null,
  locale: Locale = "en"
): string {
  const base = labelFor(value, options, locale);
  if (!value || source !== "model") return base;
  const modelWord = getUiCopy(locale).specimen.modelWord;
  if (typeof confidence === "number" && Number.isFinite(confidence)) {
    return `${base} (${modelWord}, ${Math.round(confidence * 100)}%)`;
  }
  return `${base} (${modelWord})`;
}

export function labelFor(
  value: string | null | undefined,
  options: TaxonomyOption[],
  locale: Locale = "en"
): string {
  if (!value) return getUiCopy(locale).specimen.unknown;
  const match = options.find(
    (opt) => opt.id.toLowerCase() === value.toLowerCase()
  );
  const englishLabel = match ? match.label : value;
  return translateTaxonomyLabel(match?.id ?? value, englishLabel, locale);
}

export function mediaUrlFor(
  relativePath: string,
  mediaBaseUrl = "/media"
): string {
  const base = mediaBaseUrl.replace(/\/+$/, "");
  const cleanRel = relativePath.replace(/^\/+/, "");
  return `${base}/${cleanRel}`;
}

export function formatNeighborhood(
  specimen: BundleSpecimen,
  locale: Locale = "en"
): string {
  if (specimen.location.outsideAmsterdam) {
    return (
      specimen.location.buurtName?.trim() ||
      getUiCopy(locale).specimen.outsideAmsterdam
    );
  }
  return (
    specimen.location.wijkName?.trim() ||
    specimen.location.buurtName?.trim() ||
    specimen.location.stadsdeelName?.trim() ||
    "Amsterdam"
  );
}

function aggregateCounts(
  values: Array<string | null | undefined>,
  options: TaxonomyOption[] = [],
  locale: Locale = "en"
): CountEntry[] {
  const counts = new Map<string, number>();
  for (const val of values) {
    if (!val) continue;
    counts.set(val, (counts.get(val) || 0) + 1);
  }
  return Array.from(counts.entries())
    .map(([key, count]) => ({
      key,
      label: labelFor(key, options, locale),
      count,
    }))
    .sort((a, b) =>
      b.count !== a.count ? b.count - a.count : a.label.localeCompare(b.label)
    );
}

export function computeArchiveStats(
  specimens: BundleSpecimen[],
  taxonomy: TaxonomyCatalog,
  locale: Locale = "en"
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
      taxonomy.bagOrigin,
      locale
    ),
    byBikeBrand: aggregateCounts(
      specimens.map((s) => s.taxonomy.bikeBrand),
      taxonomy.bikeBrand,
      locale
    ),
    byBagColor: aggregateCounts(
      specimens.map((s) => s.taxonomy.bagColor),
      taxonomy.bagColor,
      locale
    ),
    byCameraProfile: aggregateCounts(
      specimens.map((s) => s.camera.profile),
      taxonomy.cameraProfile,
      locale
    ),
    byWijk: aggregateCounts(specimens.map((s) => s.location.wijkName)),
  };
}
