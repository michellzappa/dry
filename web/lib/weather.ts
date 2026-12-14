import type { Locale } from "./i18n";
import type { BundleSpecimen } from "./schema";

export interface DailyWeather {
  mm: number;
  hours: number;
}

export interface WeatherDataset {
  source: string;
  updatedAt: string;
  startDate: string;
  endDate: string;
  days: Record<string, DailyWeather>;
}

export type RainBucket = "dry" | "light" | "wet";

export function rainBucketFor(mm: number): RainBucket {
  if (mm < 0.2) return "dry";
  if (mm < 3.0) return "light";
  return "wet";
}

export function formatMm(mm: number, locale: Locale = "en"): string {
  const fixed = mm.toFixed(1);
  return locale === "nl" ? `${fixed.replace(".", ",")} mm` : `${fixed} mm`;
}

export function formatWeatherLabel(
  entry: DailyWeather,
  locale: Locale = "en"
): string {
  const bucket = rainBucketFor(entry.mm);
  const mmText = formatMm(entry.mm, locale);
  if (locale === "nl") {
    if (bucket === "dry") return `Droog (${mmText})`;
    if (bucket === "light") return `Lichte regen (${mmText})`;
    return `Regen (${mmText})`;
  }
  if (bucket === "dry") return `Dry (${mmText})`;
  if (bucket === "light") return `Light rain (${mmText})`;
  return `Rain (${mmText})`;
}

let cachedWeatherPromise: Promise<WeatherDataset | null> | null = null;

export function loadWeatherData(): Promise<WeatherDataset | null> {
  if (!cachedWeatherPromise) {
    cachedWeatherPromise = fetch("/data/amsterdam-weather.json")
      .then((res) => (res.ok ? (res.json() as Promise<WeatherDataset>) : null))
      .catch(() => null);
  }
  return cachedWeatherPromise;
}

export interface MonthlyWeatherPoint {
  month: string;
  rainMm: number;
  drySightings: number;
  rainSightings: number;
  totalSightings: number;
}

export interface WeatherSummary {
  matchedCount: number;
  dryCount: number;
  lightCount: number;
  wetCount: number;
  rainyCount: number;
  dryPct: number;
  rainyPct: number;
  wettestDay: { day: string; mm: number; count: number } | null;
  months: MonthlyWeatherPoint[];
}

export function computeWeatherSummary(
  specimens: BundleSpecimen[],
  dataset: WeatherDataset | null
): WeatherSummary | null {
  if (!dataset || !dataset.days || specimens.length === 0) return null;

  let dryCount = 0;
  let lightCount = 0;
  let wetCount = 0;
  const sightingsByDay = new Map<string, number>();
  const sightingsByMonth = new Map<
    string,
    { dry: number; rain: number }
  >();

  let firstDay = "9999-99-99";
  let lastDay = "0000-00-00";

  for (const s of specimens) {
    const day = s.capturedAt.slice(0, 10);
    const w = dataset.days[day];
    if (!w) continue;
    if (day < firstDay) firstDay = day;
    if (day > lastDay) lastDay = day;

    sightingsByDay.set(day, (sightingsByDay.get(day) || 0) + 1);
    const bucket = rainBucketFor(w.mm);
    const month = day.slice(0, 7);
    const mEntry = sightingsByMonth.get(month) || { dry: 0, rain: 0 };
    if (bucket === "dry") {
      dryCount += 1;
      mEntry.dry += 1;
    } else {
      if (bucket === "light") lightCount += 1;
      else wetCount += 1;
      mEntry.rain += 1;
    }
    sightingsByMonth.set(month, mEntry);
  }

  const matchedCount = dryCount + lightCount + wetCount;
  if (matchedCount === 0) return null;

  let wettestDay: { day: string; mm: number; count: number } | null = null;
  for (const [day, count] of sightingsByDay.entries()) {
    const w = dataset.days[day];
    if (!w) continue;
    if (!wettestDay || w.mm > wettestDay.mm) {
      wettestDay = { day, mm: w.mm, count };
    }
  }

  const firstMonth = firstDay.slice(0, 7);
  const lastMonth = lastDay.slice(0, 7);
  const rainByMonth = new Map<string, number>();

  for (const [day, w] of Object.entries(dataset.days)) {
    const month = day.slice(0, 7);
    if (month < firstMonth || month > lastMonth) continue;
    rainByMonth.set(month, (rainByMonth.get(month) || 0) + w.mm);
  }

  const allMonths = [...rainByMonth.keys()].sort();
  const months: MonthlyWeatherPoint[] = allMonths.map((month) => {
    const s = sightingsByMonth.get(month) || { dry: 0, rain: 0 };
    return {
      month,
      rainMm: Math.round((rainByMonth.get(month) || 0) * 10) / 10,
      drySightings: s.dry,
      rainSightings: s.rain,
      totalSightings: s.dry + s.rain,
    };
  });

  const rainyCount = lightCount + wetCount;
  const dryPct = Math.round((dryCount / matchedCount) * 100);
  const rainyPct = 100 - dryPct;

  return {
    matchedCount,
    dryCount,
    lightCount,
    wetCount,
    rainyCount,
    dryPct,
    rainyPct,
    wettestDay,
    months,
  };
}
