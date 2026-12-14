import { timeOfDayFor } from "@/lib/format";
import type { BundleSpecimen } from "@/lib/schema";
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

function studioSharpnessScore(s: BundleSpecimen): number {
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

function hexHueSort(hex: string | null | undefined): number {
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
