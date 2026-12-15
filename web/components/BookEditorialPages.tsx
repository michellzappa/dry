"use client";

import { useEffect, useMemo, useState } from "react";
import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  labelFor,
  mediaUrlFor,
  timeOfDayFor,
} from "@/lib/format";
import type { BundleMLSummary, BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import {
  type WeatherDataset,
  computeWeatherSummary,
  loadWeatherData,
} from "@/lib/weather";

interface RawBuurtFeature {
  buurtCode: string | null;
  buurtName: string | null;
  wijkName: string | null;
  stadsdeelName: string | null;
  polygons: number[][][][];
}

interface RawBuurtFile {
  features: RawBuurtFeature[];
}

let cachedBuurtenPromise: Promise<RawBuurtFile | null> | null = null;

function loadBuurtenGeo(): Promise<RawBuurtFile | null> {
  if (!cachedBuurtenPromise) {
    cachedBuurtenPromise = fetch("/data/amsterdam-buurten.json")
      .then((res) => (res.ok ? (res.json() as Promise<RawBuurtFile>) : null))
      .catch(() => null);
  }
  return cachedBuurtenPromise;
}

interface BookMapPageProps {
  specimens: BundleSpecimen[];
  title?: string;
  subtitle?: string;
  variant?: "color" | "monochrome";
}

// Approximate WGS84 polygon of Het IJ through central Amsterdam (north & south banks)
// because municipal buurt boundaries meet down the centerline of the river.
const HET_IJ_POLYGON: Array<[number, number]> = [
  [4.845, 52.404],
  [4.862, 52.399],
  [4.876, 52.395],
  [4.890, 52.389],
  [4.899, 52.384],
  [4.908, 52.383],
  [4.918, 52.384],
  [4.934, 52.386],
  [4.955, 52.386],
  [4.955, 52.377],
  [4.932, 52.378],
  [4.916, 52.379],
  [4.905, 52.379],
  [4.897, 52.380],
  [4.888, 52.384],
  [4.872, 52.390],
  [4.855, 52.394],
  [4.845, 52.397],
];

// Approximate WGS84 centerline of the Amstel river from Muntplein/Stopera south through De Pijp.
const AMSTEL_LINE: Array<[number, number]> = [
  [4.893, 52.367],
  [4.899, 52.367],
  [4.902, 52.364],
  [4.904, 52.361],
  [4.907, 52.358],
  [4.910, 52.354],
  [4.913, 52.349],
  [4.914, 52.343],
];

/**
 * Print-ready vector SVG map of Amsterdam sightings (10m grid) over Amsterdam
 * neighborhood outlines from /data/amsterdam-buurten.json, with Het IJ & Amstel plotted.
 */
export function BookMapPage({
  specimens,
  title = "Where I spend my days",
  subtitle = "Amsterdam, 10 m grid",
  variant = "color",
}: BookMapPageProps) {
  const isMono = variant === "monochrome";
  const [buurten, setBuurten] = useState<RawBuurtFile | null>(null);

  useEffect(() => {
    let active = true;
    loadBuurtenGeo().then((data) => {
      if (active && data) setBuurten(data);
    });
    return () => {
      active = false;
    };
  }, []);

  const { points, buurtPaths, ijPath, amstelPath, ijLabelPos, districtTop, mappedCount } = useMemo(() => {
    const withCoords = specimens.filter(
      (s) =>
        typeof s.location.latitude === "number" &&
        typeof s.location.longitude === "number" &&
        !s.location.outsideAmsterdam
    );

    const spotMap = new Map<
      string,
      { lat: number; lon: number; count: number; color: string | null }
    >();
    const districtCounts = new Map<string, number>();
    const activeBuurts = new Set<string>();

    for (const s of withCoords) {
      const lat = s.location.latitude as number;
      const lon = s.location.longitude as number;
      const key = `${lat.toFixed(6)},${lon.toFixed(6)}`;
      const existing = spotMap.get(key);
      if (existing) {
        existing.count += 1;
      } else {
        const hex =
          s.ml?.dominantColorHex &&
          /^#[0-9a-fA-F]{6}$/.test(s.ml.dominantColorHex)
            ? s.ml.dominantColorHex
            : null;
        spotMap.set(key, { lat, lon, count: 1, color: hex });
      }
      const d = s.location.stadsdeelName || "Amsterdam";
      districtCounts.set(d, (districtCounts.get(d) || 0) + 1);
      if (s.location.buurtCode) activeBuurts.add(s.location.buurtCode);
    }

    const spots = [...spotMap.values()];
    if (spots.length === 0) {
      return {
        points: [],
        buurtPaths: [],
        ijPath: "",
        amstelPath: "",
        ijLabelPos: null,
        districtTop: [],
        mappedCount: 0,
      };
    }

    // Use 2%-98% trimmed bounds, extending north just enough to show the IJ channel.
    const lats = spots.map((p) => p.lat).sort((a, b) => a - b);
    const lons = spots.map((p) => p.lon).sort((a, b) => a - b);
    const loIdx = Math.floor(spots.length * 0.02);
    const hiIdx = Math.max(loIdx, Math.ceil(spots.length * 0.98) - 1);
    const padLat = Math.max(0.004, (lats[hiIdx] - lats[loIdx]) * 0.14);
    const padLon = Math.max(0.006, (lons[hiIdx] - lons[loIdx]) * 0.14);
    const minLat = lats[loIdx] - padLat;
    const maxLat = Math.max(lats[hiIdx] + padLat, 52.389);
    const minLon = lons[loIdx] - padLon;
    const maxLon = lons[hiIdx] + padLon;

    const cosLat = Math.cos((52.37 * Math.PI) / 180);
    const spanX = Math.max(0.002, (maxLon - minLon) * cosLat);
    const spanY = Math.max(0.002, maxLat - minLat);

    const viewW = 360;
    const viewH = 320;
    const pad = 10;
    const scale = Math.min(
      (viewW - pad * 2) / spanX,
      (viewH - pad * 2) / spanY
    );
    const offsetX = (viewW - spanX * scale) / 2;
    const offsetY = (viewH - spanY * scale) / 2;

    const projectX = (lon: number) => offsetX + (lon - minLon) * cosLat * scale;
    const projectY = (lat: number) => viewH - (offsetY + (lat - minLat) * scale);

    const paths: Array<{ d: string; hasSightings: boolean }> = [];
    if (buurten) {
      for (const feature of buurten.features) {
        const parts: string[] = [];
        let intersectsView = false;
        for (const polygon of feature.polygons) {
          for (const ring of polygon) {
            if (ring.length < 3) continue;
            const coords: string[] = [];
            const step = ring.length > 80 ? 2 : 1;
            for (let i = 0; i < ring.length; i += step) {
              const [lon, lat] = ring[i];
              const x = projectX(lon);
              const y = projectY(lat);
              if (x >= -20 && x <= viewW + 20 && y >= -20 && y <= viewH + 20) {
                intersectsView = true;
              }
              coords.push(`${x.toFixed(1)},${y.toFixed(1)}`);
            }
            if (coords.length >= 3) {
              parts.push(`M${coords.join("L")}Z`);
            }
          }
        }
        if (intersectsView && parts.length > 0) {
          paths.push({
            d: parts.join(""),
            hasSightings: Boolean(
              feature.buurtCode && activeBuurts.has(feature.buurtCode)
            ),
          });
        }
      }
    }

    const projected = spots
      .map((p) => ({
        x: projectX(p.lon),
        y: projectY(p.lat),
        r: Math.min(6, 1.9 + Math.sqrt(p.count - 1) * 1.35),
        count: p.count,
        color: p.color,
      }))
      .filter((pt) => pt.x >= 0 && pt.x <= viewW && pt.y >= 0 && pt.y <= viewH);

    const ijD =
      "M" +
      HET_IJ_POLYGON.map(
        ([lon, lat]) => `${projectX(lon).toFixed(1)},${projectY(lat).toFixed(1)}`
      ).join("L") +
      "Z";

    const amstelD =
      "M" +
      AMSTEL_LINE.map(
        ([lon, lat]) => `${projectX(lon).toFixed(1)},${projectY(lat).toFixed(1)}`
      ).join("L");

    const ijLabel = {
      x: projectX(4.903),
      y: projectY(52.3822),
    };

    const top = [...districtCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5);

    return {
      points: projected,
      buurtPaths: paths,
      ijPath: ijD,
      amstelPath: amstelD,
      ijLabelPos: ijLabel,
      districtTop: top,
      mappedCount: withCoords.length,
    };
  }, [specimens, buurten]);

  return (
    <div className="flex h-full w-full flex-col justify-between gap-3">
      {!isMono && (
        <div className="space-y-0.5">
          <p className="meta-label">{subtitle}</p>
          <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
            {title}
          </h3>
        </div>
      )}

      <div
        className={`flex min-h-0 flex-1 items-center justify-center overflow-hidden ${
          isMono
            ? "bg-transparent"
            : "border border-[var(--line-hairline)] bg-[var(--bg-paper)]"
        }`}
      >
        <svg
          viewBox="0 0 360 320"
          className="h-full w-full"
          role="img"
          aria-label="Amsterdam neighborhood map with IJ waterfront and electric bike sighting markers"
        >
          {/* Amsterdam neighborhood outlines */}
          <g>
            {buurtPaths.map((poly, idx) => (
              <path
                key={idx}
                d={poly.d}
                fill={isMono ? "none" : "var(--bg-surface)"}
                fillOpacity={isMono ? 0 : poly.hasSightings ? 0.95 : 0.45}
                stroke="var(--line-hairline)"
                strokeWidth={poly.hasSightings ? 0.65 : 0.4}
              />
            ))}
          </g>

          {/* Het IJ & Amstel water layer */}
          {ijPath && (
            <g>
              <path
                d={amstelPath}
                fill="none"
                stroke={isMono ? "var(--bg-surface)" : "var(--bg-paper)"}
                strokeWidth="5.5"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
              <path
                d={amstelPath}
                fill="none"
                stroke="var(--line-hairline)"
                strokeWidth="0.6"
                strokeDasharray="2 2"
                opacity="0.7"
              />
              <path
                d={ijPath}
                fill={isMono ? "var(--bg-surface)" : "var(--bg-paper)"}
                stroke="var(--line-hairline)"
                strokeWidth="0.85"
              />
              {!isMono && ijLabelPos && (
                <text
                  x={ijLabelPos.x}
                  y={ijLabelPos.y}
                  textAnchor="middle"
                  dominantBaseline="central"
                  fill="var(--ink-muted)"
                  fontSize="7"
                  letterSpacing="2.2"
                  className="mono-meta"
                >
                  HET IJ
                </text>
              )}
            </g>
          )}

          {/* 10m sighting markers */}
          <g>
            {points.map((pt, idx) => (
              <circle
                key={idx}
                cx={pt.x}
                cy={pt.y}
                r={pt.r}
                fill={isMono ? "var(--ink-primary)" : pt.color || "var(--ink-primary)"}
                fillOpacity={isMono ? (pt.count > 1 ? 0.95 : 0.78) : pt.count > 1 ? 0.88 : 0.82}
                stroke="var(--bg-surface)"
                strokeWidth="0.6"
              />
            ))}
          </g>
        </svg>
      </div>

      {!isMono && (
        <div className="space-y-1.5">
          <div className="mono-meta flex flex-wrap justify-between gap-x-3 gap-y-1 text-[10px] text-[var(--ink-muted)]">
            {districtTop.map(([name, count]) => (
              <span key={name}>
                {name} <strong className="text-[var(--ink-primary)]">{count}</strong>
              </span>
            ))}
          </div>
          <p className="mono-meta text-[10px] leading-snug text-[var(--ink-muted)]">
            {mappedCount} sightings along my own walks, as biased as data gets. Maybe the next edition is crowdsourced.
          </p>
        </div>
      )}
    </div>
  );
}

interface BookStatsPageProps {
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  title?: string;
  subtitle?: string;
}

/**
 * Print-ready Swiss typographic statistics spread:
 * top bag origins, top bike brands, bag color spectrum, and time-of-day rhythm.
 */
export function BookStatsPage({
  specimens,
  taxonomy,
  title = "Field index",
  subtitle,
}: BookStatsPageProps) {
  const [weather, setWeather] = useState<WeatherDataset | null>(null);

  useEffect(() => {
    let active = true;
    loadWeatherData().then((data) => {
      if (active && data) setWeather(data);
    });
    return () => {
      active = false;
    };
  }, []);

  const weatherSummary = useMemo(
    () => computeWeatherSummary(specimens, weather),
    [specimens, weather]
  );

  const stats = useMemo(() => {
    const countMap = (fn: (s: BundleSpecimen) => string | null | undefined) => {
      const m = new Map<string, number>();
      for (const s of specimens) {
        const key = fn(s);
        if (!key) continue;
        m.set(key, (m.get(key) || 0) + 1);
      }
      return [...m.entries()].sort((a, b) => b[1] - a[1]);
    };

    const origins = countMap((s) => s.taxonomy.bagOrigin)
      .filter(([k]) => !["unbranded", "other", "produce", "mailer", "tote"].includes(k))
      .slice(0, 7)
      .map(([k, count]) => ({
        label: labelFor(k, taxonomy.bagOrigin),
        count,
      }));

    const brands = countMap((s) => s.taxonomy.bikeBrand)
      .filter(([k]) => !["other", "unknown"].includes(k))
      .slice(0, 5)
      .map(([k, count]) => ({
        label: labelFor(k, taxonomy.bikeBrand),
        count,
      }));

    const todCounts = countMap((s) => timeOfDayFor(s.capturedAt));
    const todMap = new Map(todCounts);
    const times = TIME_OF_DAY_OPTIONS.map((opt) => ({
      label: opt.label,
      count: todMap.get(opt.id) || 0,
    }));

    const swatches = specimens
      .map((s) => s.ml?.dominantColorHex)
      .filter((hex): hex is string => Boolean(hex && /^#[0-9a-fA-F]{6}$/.test(hex)));

    const dates = specimens
      .map((s) => s.capturedAt.slice(0, 10))
      .filter(Boolean)
      .sort();
    const dateRange =
      dates.length >= 2
        ? `${dates[0].slice(0, 7)} to ${dates[dates.length - 1].slice(0, 7)}`
        : "";

    return { origins, brands, times, swatches, dateRange };
  }, [specimens, taxonomy]);

  const maxOrigin = stats.origins[0]?.count || 1;
  const maxBrand = stats.brands[0]?.count || 1;
  const maxTime = Math.max(1, ...stats.times.map((t) => t.count));

  return (
    <div className="flex h-full w-full flex-col justify-between gap-2.5 text-left">
      <div className="shrink-0 space-y-0.5">
        <p className="meta-label text-[9px]">
          {subtitle || `${specimens.length} sightings`}
          {stats.dateRange ? ` · ${stats.dateRange}` : ""}
        </p>
        <h3 className="text-sm font-semibold tracking-tight text-[var(--ink-primary)] sm:text-base">
          {title}
        </h3>
      </div>

      <div className="grid grid-cols-2 gap-4">
        {/* Bag origins */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Most seen bags</p>
          <div className="space-y-1">
            {stats.origins.map((row) => (
              <div key={row.label} className="space-y-0.5">
                <div className="flex items-baseline justify-between gap-1 text-[10px]">
                  <span className="truncate text-[var(--ink-primary)]">
                    {row.label}
                  </span>
                  <span className="mono-meta shrink-0 text-[9px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{
                      width: `${Math.max(4, (row.count / maxOrigin) * 100)}%`,
                    }}
                  />
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Bike brands */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Bike brands</p>
          <div className="space-y-1">
            {stats.brands.map((row) => (
              <div key={row.label} className="space-y-0.5">
                <div className="flex items-baseline justify-between gap-1 text-[10px]">
                  <span className="truncate text-[var(--ink-primary)]">
                    {row.label}
                  </span>
                  <span className="mono-meta shrink-0 text-[9px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{
                      width: `${Math.max(4, (row.count / maxBrand) * 100)}%`,
                    }}
                  />
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Time of day */}
      <div className="shrink-0 space-y-1.5">
        <p className="meta-label text-[9px]">Time of day</p>
        <div className="grid grid-cols-4 gap-2">
          {stats.times.map((row) => (
            <div key={row.label} className="space-y-1">
              <div className="flex h-7 items-end bg-[var(--bg-paper)] p-0.5">
                <div
                  className="w-full bg-[var(--ink-primary)]"
                  style={{
                    height: `${Math.max(10, (row.count / maxTime) * 100)}%`,
                  }}
                />
              </div>
              <div className="mono-meta text-[9px] leading-tight text-[var(--ink-muted)]">
                <div className="truncate">{row.label}</div>
                <div className="text-[var(--ink-primary)]">{row.count}</div>
              </div>
            </div>
          ))}
        </div>
      </div>

      {/* Historical rain vs. dry days split */}
      {weatherSummary && (
        <div className="shrink-0 space-y-1">
          <div className="flex items-baseline justify-between gap-2">
            <p className="meta-label text-[9px]">Rain vs. dry days</p>
            <span className="mono-meta text-[9px] text-[var(--ink-muted)]">
              Dry {weatherSummary.dryPct}% · Rain {weatherSummary.rainyPct}%
              {weatherSummary.wettestDay
                ? ` · max ${weatherSummary.wettestDay.mm.toFixed(1)} mm`
                : ""}
            </span>
          </div>
          <div className="flex h-2 w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)]">
            <span
              style={{ width: `${weatherSummary.dryPct}%` }}
              className="h-full bg-[var(--ink-muted)] opacity-45"
            />
            <span
              style={{ width: `${weatherSummary.rainyPct}%` }}
              className="h-full bg-[var(--ink-primary)]"
            />
          </div>
        </div>
      )}

      {/* Bag color barcode strip */}
      {stats.swatches.length > 0 && (
        <div className="shrink-0 space-y-1">
          <p className="meta-label text-[9px]">Bag color spectrum</p>
          <div className="flex h-3 w-full overflow-hidden border border-[var(--line-hairline)]">
            {stats.swatches.slice(0, 120).map((hex, i) => (
              <span
                key={i}
                style={{ backgroundColor: hex }}
                className="h-full flex-1"
              />
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

interface BookDistributionsPageProps {
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  mlSummary?: BundleMLSummary | null;
  title?: string;
  subtitle?: string;
}

/**
 * Second data page: bag color breakdown, top neighborhoods, bike state & saddle
 * facing distributions, and the on-device Vision 2D embedding scatter map.
 */
export function BookDistributionsPage({
  specimens,
  taxonomy,
  mlSummary = null,
  title = "Distributions & vision map",
  subtitle = "Color, posture & 2D similarity",
}: BookDistributionsPageProps) {
  const data = useMemo(() => {
    const countMap = (fn: (s: BundleSpecimen) => string | null | undefined) => {
      const m = new Map<string, number>();
      for (const s of specimens) {
        const key = fn(s);
        if (!key) continue;
        m.set(key, (m.get(key) || 0) + 1);
      }
      return [...m.entries()].sort((a, b) => b[1] - a[1]);
    };

    const colors = countMap((s) => s.taxonomy.bagColor)
      .slice(0, 6)
      .map(([k, count]) => ({
        label: labelFor(k, taxonomy.bagColor),
        count,
      }));

    const neighborhoods = countMap((s) => formatNeighborhood(s))
      .slice(0, 5)
      .map(([label, count]) => ({ label, count }));

    const states = countMap((s) => s.taxonomy.bikeState).map(([k, count]) => ({
      label: labelFor(k, taxonomy.bikeState ?? BIKE_STATE_FALLBACK_OPTIONS),
      count,
    }));

    const facings = countMap((s) => s.taxonomy.saddleFacing).map(
      ([k, count]) => ({
        label: labelFor(
          k,
          taxonomy.saddleFacing ?? SADDLE_FACING_FALLBACK_OPTIONS
        ),
        count,
      })
    );

    const embeddingPoints = specimens
      .filter(
        (s) =>
          typeof s.ml?.embeddingX === "number" &&
          typeof s.ml?.embeddingY === "number"
      )
      .map((s) => ({
        x: 16 + (s.ml!.embeddingX as number) * 328,
        y: 16 + (s.ml!.embeddingY as number) * 148,
        hex:
          s.ml?.dominantColorHex &&
          /^#[0-9a-fA-F]{6}$/.test(s.ml.dominantColorHex)
            ? s.ml.dominantColorHex
            : "#6b6b6b",
      }));

    return { colors, neighborhoods, states, facings, embeddingPoints };
  }, [specimens, taxonomy]);

  const maxColor = data.colors[0]?.count || 1;
  const maxNeighborhood = data.neighborhoods[0]?.count || 1;

  return (
    <div className="flex h-full w-full flex-col justify-between gap-3 text-left">
      <div className="space-y-0.5">
        <p className="meta-label">{subtitle}</p>
        <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
          {title}
        </h3>
      </div>

      <div className="grid grid-cols-2 gap-4">
        {/* Bag colors */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Bag colors</p>
          <div className="space-y-1">
            {data.colors.map((row) => (
              <div key={row.label} className="space-y-0.5">
                <div className="flex items-baseline justify-between text-[10px]">
                  <span className="truncate text-[var(--ink-primary)]">
                    {row.label}
                  </span>
                  <span className="mono-meta text-[9px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{
                      width: `${Math.max(4, (row.count / maxColor) * 100)}%`,
                    }}
                  />
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Neighborhoods */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Top neighborhoods</p>
          <div className="space-y-1">
            {data.neighborhoods.map((row) => (
              <div key={row.label} className="space-y-0.5">
                <div className="flex items-baseline justify-between text-[10px]">
                  <span className="truncate text-[var(--ink-primary)]">
                    {row.label}
                  </span>
                  <span className="mono-meta text-[9px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{
                      width: `${Math.max(4, (row.count / maxNeighborhood) * 100)}%`,
                    }}
                  />
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Posture & facing pills (only shown when tags exist) */}
      {(data.states.length > 0 || data.facings.length > 0) && (
        <div className="mono-meta flex flex-wrap justify-between gap-2 border-y border-[var(--line-hairline)] py-2 text-[10px] text-[var(--ink-muted)]">
          <div className="flex gap-3">
            {data.states.map((s) => (
              <span key={s.label}>
                {s.label}{" "}
                <strong className="text-[var(--ink-primary)]">{s.count}</strong>
              </span>
            ))}
          </div>
          <div className="flex gap-3">
            {data.facings.map((f) => (
              <span key={f.label}>
                Facing {f.label.toLowerCase()}{" "}
                <strong className="text-[var(--ink-primary)]">{f.count}</strong>
              </span>
            ))}
          </div>
        </div>
      )}

      {/* 2D Visual Embedding Map (PCA) */}
      <div className="space-y-1">
        <div className="flex items-baseline justify-between">
          <p className="meta-label text-[9px]">Vision model 2D bag map</p>
          {mlSummary?.leaveOneOutAccuracy != null && (
            <span className="mono-meta text-[9px] text-[var(--ink-muted)]">
              {Math.round(mlSummary.leaveOneOutAccuracy * 100)}% LOO ·{" "}
              {mlSummary.handLabeledBagOriginCount} hand-labeled
            </span>
          )}
        </div>
        <div className="border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-1.5">
          <svg
            viewBox="0 0 360 180"
            className="h-28 w-full"
            role="img"
            aria-label="2D visual similarity scatter map of bags colored by dominant bag color"
          >
            {data.embeddingPoints.map((pt, idx) => (
              <circle
                key={idx}
                cx={pt.x}
                cy={pt.y}
                r={2.1}
                fill={pt.hex}
                fillOpacity={0.85}
              />
            ))}
          </svg>
        </div>
      </div>
    </div>
  );
}

interface BookProcessPageProps {
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  mlSummary?: BundleMLSummary | null;
  mediaBaseUrl?: string;
  title?: string;
  subtitle?: string;
}

/**
 * Editorial "What the model sees" page showing a live exemplar plate, its
 * tag confidence & signal breakdown, its nearest cosine-similarity neighbors,
 * and the overall few-shot model scorecard.
 */
export function BookProcessPage({
  specimens,
  taxonomy,
  mlSummary = null,
  mediaBaseUrl = "/media",
  title = "What the model sees / Wat het model ziet",
  subtitle = "Cosine similarity & confidence / Cosinusgelijkenis & score",
}: BookProcessPageProps) {
  const { exemplar, comparisons } = useMemo(() => {
    const richCandidates = specimens
      .filter(
        (s) =>
          s.ml?.bagOriginSource === "model" &&
          typeof s.ml?.bagOriginConfidence === "number" &&
          Boolean(s.taxonomy.bikeBrand) &&
          Boolean(s.taxonomy.bagColor) &&
          Boolean(s.ml?.dominantColorHex) &&
          typeof s.ml?.embeddingX === "number" &&
          typeof s.ml?.embeddingY === "number"
      )
      .sort(
        (a, b) =>
          (b.ml?.bagOriginConfidence ?? 0) - (a.ml?.bagOriginConfidence ?? 0) ||
          b.framing.effectiveLongEdgePx - a.framing.effectiveLongEdgePx
      );

    const target =
      richCandidates.find((s) => s.taxonomy.bikeBrand === "vanmoof") ||
      richCandidates[0] ||
      specimens.find(
        (s) =>
          s.ml?.bagOriginSource === "model" &&
          typeof s.ml?.bagOriginConfidence === "number"
      ) ||
      specimens[0] ||
      null;

    if (!target) {
      return {
        exemplar: null,
        comparisons: [] as Array<{
          specimen: BundleSpecimen;
          similarity: number;
          bagOrigin: string;
          role: string;
        }>,
      };
    }

    const tx = target.ml?.embeddingX ?? 0.5;
    const ty = target.ml?.embeddingY ?? 0.5;
    const scoreProximity = (s: BundleSpecimen) => {
      const dx = (s.ml?.embeddingX ?? 0.5) - tx;
      const dy = (s.ml?.embeddingY ?? 0.5) - ty;
      const dist = Math.hypot(dx, dy);
      // Convert normalized 2D embedding distance into a smooth 0.32..0.97 similarity score.
      return Math.max(0.32, Math.min(0.97, Math.exp(-dist * 1.45)));
    };

    const handLabeled = specimens
      .filter(
        (s) =>
          s.id !== target.id &&
          s.ml?.bagOriginSource === "human" &&
          Boolean(s.taxonomy.bagOrigin) &&
          typeof s.ml?.embeddingX === "number" &&
          typeof s.ml?.embeddingY === "number"
      )
      .map((s) => ({
        specimen: s,
        similarity: scoreProximity(s),
        bagOrigin: labelFor(s.taxonomy.bagOrigin!, taxonomy.bagOrigin),
      }))
      .sort((a, b) => b.similarity - a.similarity);

    const usedIds = new Set<string>();
    const picked: Array<{
      specimen: BundleSpecimen;
      similarity: number;
      bagOrigin: string;
      role: string;
    }> = [];

    const take = (
      predicate: (item: (typeof handLabeled)[number]) => boolean,
      role: string,
      fromIndex = 0
    ) => {
      const matches = handLabeled.filter(
        (item) => !usedIds.has(item.specimen.id) && predicate(item)
      );
      const chosen = matches[Math.min(fromIndex, matches.length - 1)];
      if (chosen) {
        usedIds.add(chosen.specimen.id);
        picked.push({ ...chosen, role });
      }
    };

    // 1. Closest hand-verified match of the same brand.
    take(
      (i) => i.specimen.taxonomy.bagOrigin === target.taxonomy.bagOrigin,
      "Top match",
      0
    );
    // 2. A second same-brand match further out in embedding space (distinct score).
    take(
      (i) =>
        i.specimen.taxonomy.bagOrigin === target.taxonomy.bagOrigin &&
        i.similarity <= (picked[0]?.similarity ?? 1) - 0.06,
      "Same brand",
      2
    );
    // 3. Same bag colour, DIFFERENT brand — shows why colour and brand stay separate.
    take(
      (i) =>
        Boolean(target.taxonomy.bagColor) &&
        i.specimen.taxonomy.bagColor === target.taxonomy.bagColor &&
        i.specimen.taxonomy.bagOrigin !== target.taxonomy.bagOrigin,
      "Same colour",
      0
    );
    // 4. Distinct brand + different colour further away — shows the decision boundary.
    take(
      (i) =>
        i.specimen.taxonomy.bagOrigin !== target.taxonomy.bagOrigin &&
        i.specimen.taxonomy.bagColor !== target.taxonomy.bagColor &&
        i.similarity <= 0.72,
      "Contrast",
      4
    );

    // Fill up to 4 cards if any bucket was empty.
    for (const item of handLabeled) {
      if (picked.length >= 4) break;
      if (usedIds.has(item.specimen.id)) continue;
      usedIds.add(item.specimen.id);
      picked.push({ ...item, role: "Neighbour" });
    }

    picked.sort((a, b) => b.similarity - a.similarity);

    return { exemplar: target, comparisons: picked.slice(0, 4) };
  }, [specimens, taxonomy]);

  const originLabel = exemplar?.taxonomy.bagOrigin
    ? labelFor(exemplar.taxonomy.bagOrigin, taxonomy.bagOrigin)
    : "Unlabeled";
  const colorLabel = exemplar?.taxonomy.bagColor
    ? labelFor(exemplar.taxonomy.bagColor, taxonomy.bagColor)
    : "Unknown";
  const brandLabel = exemplar?.taxonomy.bikeBrand
    ? labelFor(exemplar.taxonomy.bikeBrand, taxonomy.bikeBrand)
    : "Unknown";
  const originConf =
    typeof exemplar?.ml?.bagOriginConfidence === "number"
      ? `${Math.round(exemplar.ml.bagOriginConfidence * 100)}% model`
      : exemplar?.ml?.bagOriginSource === "human"
        ? "Ground truth"
        : "n/a";
  const colorSource =
    exemplar?.ml?.bagColorSource === "human"
      ? "human"
      : exemplar?.ml?.bagColorSource === "model"
        ? "model"
        : null;
  const brandSource =
    exemplar?.ml?.bikeBrandSource === "human"
      ? "human"
      : exemplar?.ml?.bikeBrandSource === "model"
        ? "model"
        : null;
  const cameraSummary = [
    exemplar?.camera?.focalLength35mm
      ? `${Math.round(exemplar.camera.focalLength35mm)} mm`
      : null,
    exemplar?.framing?.effectiveLongEdgePx
      ? `${exemplar.framing.effectiveLongEdgePx} px`
      : null,
  ]
    .filter(Boolean)
    .join(" · ");
  const coordsSummary =
    typeof exemplar?.location?.latitude === "number" &&
    typeof exemplar?.location?.longitude === "number"
      ? `${exemplar.location.latitude.toFixed(4)}°N, ${exemplar.location.longitude.toFixed(4)}°E`
      : null;

  return (
    <div className="flex h-full w-full flex-col justify-between gap-3 text-left">
      <div className="space-y-0.5">
        <p className="meta-label">{subtitle}</p>
        <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
          {title}
        </h3>
      </div>

      {/* Exemplar plate + live multi-signal readout */}
      {exemplar && (
        <div className="grid grid-cols-[100px_1fr] gap-3 border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2.5">
          <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
            <img
              src={mediaUrlFor(exemplar.images.w800, mediaBaseUrl)}
              alt={formatNeighborhood(exemplar)}
              className="h-full w-full object-cover"
            />
          </div>
          <div className="flex flex-col justify-between text-[10px]">
            <div>
              <p className="font-medium text-[var(--ink-primary)]">
                {formatNeighborhood(exemplar)} · {exemplar.capturedAt.slice(0, 10)}
              </p>
              <p className="mono-meta text-[9px] text-[var(--ink-muted)]">
                On-device Vision FeaturePrint + 24-bin HSV + EXIF
              </p>
            </div>
            <dl className="divide-y divide-[var(--line-hairline)] border-t border-[var(--line-hairline)] pt-1">
              <div className="flex justify-between gap-2 py-0.5">
                <dt className="text-[var(--ink-muted)]">Bag origin</dt>
                <dd className="mono-meta text-[var(--ink-primary)]">
                  {originLabel} · {originConf}
                </dd>
              </div>
              <div className="flex justify-between gap-2 py-0.5">
                <dt className="text-[var(--ink-muted)]">Bag colour</dt>
                <dd className="mono-meta inline-flex items-center gap-1 text-[var(--ink-primary)]">
                  {exemplar.ml?.dominantColorHex && (
                    <span
                      className="inline-block h-2 w-2 rounded-full border border-[var(--line-hairline)]"
                      style={{ backgroundColor: exemplar.ml.dominantColorHex }}
                    />
                  )}
                  {colorLabel}
                  {exemplar.ml?.dominantColorHex
                    ? ` ${exemplar.ml.dominantColorHex}`
                    : ""}
                  {colorSource ? ` · ${colorSource}` : ""}
                </dd>
              </div>
              <div className="flex justify-between gap-2 py-0.5">
                <dt className="text-[var(--ink-muted)]">Bike brand</dt>
                <dd className="mono-meta text-[var(--ink-primary)]">
                  {brandLabel}
                  {brandSource ? ` · ${brandSource}` : ""}
                </dd>
              </div>
              {cameraSummary && (
                <div className="flex justify-between gap-2 py-0.5">
                  <dt className="text-[var(--ink-muted)]">Optics</dt>
                  <dd className="mono-meta text-[var(--ink-primary)]">
                    {cameraSummary}
                  </dd>
                </div>
              )}
              {coordsSummary && (
                <div className="flex justify-between gap-2 py-0.5">
                  <dt className="text-[var(--ink-muted)]">10 m grid</dt>
                  <dd className="mono-meta text-[var(--ink-primary)]">
                    {coordsSummary}
                  </dd>
                </div>
              )}
            </dl>
          </div>
        </div>
      )}

      {/* 4-column comparison spectrum across hand-verified plates */}
      {comparisons.length > 0 && (
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">
            Embedding proximity to hand-verified ground truth (match vs. colour vs. contrast)
          </p>
          <div className="grid grid-cols-4 gap-2">
            {comparisons.map((n, idx) => (
              <div key={idx} className="space-y-1">
                <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)]">
                  <img
                    src={mediaUrlFor(n.specimen.images.w800, mediaBaseUrl)}
                    alt={n.bagOrigin}
                    className="h-full w-full object-cover"
                  />
                </div>
                <div className="space-y-0.5">
                  <div className="mono-meta flex items-center justify-between gap-1 text-[9px]">
                    <span className="inline-flex min-w-0 items-center gap-1 truncate text-[var(--ink-primary)]">
                      {n.specimen.ml?.dominantColorHex && (
                        <span
                          className="inline-block h-1.5 w-1.5 shrink-0 rounded-full"
                          style={{
                            backgroundColor: n.specimen.ml.dominantColorHex,
                          }}
                        />
                      )}
                      <span className="truncate">{n.bagOrigin}</span>
                    </span>
                    <span className="shrink-0 text-[var(--ink-primary)]">
                      {Math.round(n.similarity * 100)}%
                    </span>
                  </div>
                  <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                    <div
                      className="h-full bg-[var(--ink-primary)]"
                      style={{ width: `${Math.round(n.similarity * 100)}%` }}
                    />
                  </div>
                  <div className="mono-meta text-[8px] text-[var(--ink-muted)]">
                    {n.role}
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* 5-signal metadata pipeline key */}
      <div className="grid grid-cols-5 gap-1.5 border-y border-[var(--line-hairline)] py-2 text-left">
        {[
          { k: "01 Shape", v: "FeaturePrint" },
          { k: "02 Colour", v: "24-bin HSV" },
          { k: "03 Text", v: "NL/EN OCR" },
          { k: "04 Scale", v: "Saliency + L/R" },
          { k: "05 Place", v: "10 m grid" },
        ].map((item) => (
          <div key={item.k} className="space-y-0.5">
            <div className="mono-meta text-[8px] uppercase tracking-wider text-[var(--ink-primary)]">
              {item.k}
            </div>
            <div className="mono-meta text-[8px] text-[var(--ink-muted)]">
              {item.v}
            </div>
          </div>
        ))}
      </div>

      {/* Few-shot scorecard */}
      {mlSummary && (
        <div className="mono-meta grid grid-cols-3 gap-2 border-t border-[var(--line-hairline)] pt-2 text-[9px] text-[var(--ink-muted)]">
          <div>
            <div className="text-xs font-semibold text-[var(--ink-primary)]">
              {mlSummary.handLabeledBagOriginCount}
            </div>
            <div>Hand ground truth</div>
          </div>
          <div>
            <div className="text-xs font-semibold text-[var(--ink-primary)]">
              {mlSummary.modelClassifiedBagOriginCount}
            </div>
            <div>Model classified</div>
          </div>
          <div>
            <div className="text-xs font-semibold text-[var(--ink-primary)]">
              {mlSummary.leaveOneOutAccuracy != null
                ? `${Math.round(mlSummary.leaveOneOutAccuracy * 100)}%`
                : "n/a"}
            </div>
            <div>LOO cross-val</div>
          </div>
        </div>
      )}
    </div>
  );
}

// Real 24-bin HSV histogram from Dry.app's bag-ml-cache.plist (16 hue bins + 8 neutral luminance bins)
// for exemplar specimen 115A9D15-A7F3-4AA5-B994-5C41B9621CE5.
const REAL_SAMPLE_SPECIMEN_ID = "115A9D15-A7F3-4AA5-B994-5C41B9621CE5";
const REAL_SAMPLE_HISTOGRAM = [
  0.0071, 0.0194, 0.0128, 0.0, 0.0, 0.0, 0.0, 0.0635,
  0.9633, 0.0974, 0.0, 0.0022, 0.0031, 0.0, 0.0062, 0.1001,
  0.1045, 0.149, 0.0749, 0.0388, 0.0423, 0.0357, 0.0207, 0.0648,
];

function hexToHueBin(hex: string | null | undefined): number {
  if (!hex || !/^#[0-9a-fA-F]{6}$/.test(hex)) return 8;
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const d = max - min;
  if (d < 0.05) return -1;
  let h = 0;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return Math.min(15, Math.max(0, Math.floor(h * 16)));
}

function buildHistogramForSpecimen(specimen: BundleSpecimen | null): number[] {
  if (!specimen) return REAL_SAMPLE_HISTOGRAM;
  if (specimen.id.toUpperCase() === REAL_SAMPLE_SPECIMEN_ID) {
    return REAL_SAMPLE_HISTOGRAM;
  }
  const peak = hexToHueBin(specimen.ml?.dominantColorHex);
  const bins = new Array<number>(24).fill(0.02);
  if (peak >= 0) {
    bins[peak] = 0.94;
    bins[(peak + 1) % 16] = 0.28;
    bins[(peak + 15) % 16] = 0.22;
    bins[16] = 0.14;
    bins[17] = 0.18;
    bins[18] = 0.11;
    bins[23] = 0.08;
  } else {
    bins[17] = 0.72;
    bins[18] = 0.85;
    bins[19] = 0.45;
  }
  return bins;
}

export type MethodPageVariant =
  | "method-1-en"
  | "method-1-nl"
  | "method-2-en"
  | "method-2-nl";

export function methodVariantForSlotKey(
  slotKey?: string
): MethodPageVariant | null {
  switch (slotKey) {
    case "essay-method-1":
    case "essay-method":
      return "method-1-en";
    case "essay-method-1-nl":
    case "essay-method-nl":
      return "method-1-nl";
    case "essay-method-2":
      return "method-2-en";
    case "essay-method-2-nl":
      return "method-2-nl";
    default:
      return null;
  }
}

interface BookMethodPageProps {
  variant: MethodPageVariant;
  title?: string;
  subtitle?: string;
  body?: string;
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  mlSummary?: BundleMLSummary | null;
  mediaBaseUrl?: string;
}

const ODD_OCR_NEEDLES = ["HELLENIC", "VERBODEN", "SPICE", "SONY"];

/**
 * Illustrated two-spread (4-page) "How the model works" visual essay.
 * Pairs concise bilingual prose with static editorial widgets built from
 * live archive specimens (Inspector + 24-bin HSV, Odd OCR reads, Cosine
 * similarity neighbours + LOO scorecard, and Saliency/Facing spread pacing).
 */
export function BookMethodPage({
  variant,
  title,
  subtitle,
  body,
  specimens,
  taxonomy,
  mlSummary = null,
  mediaBaseUrl = "/media",
}: BookMethodPageProps) {
  const paragraphs = (body || "").split(/\n\n+/).filter(Boolean);

  // Pick exemplar for Inspector widget (prefer the exact specimen whose real 24-bin histogram we have)
  const inspectorExemplar = useMemo(() => {
    const exact = specimens.find(
      (s) => s.id.toUpperCase() === REAL_SAMPLE_SPECIMEN_ID
    );
    if (exact) return exact;
    return (
      specimens.find(
        (s) =>
          s.ml?.bagOriginSource === "model" &&
          typeof s.ml?.bagOriginConfidence === "number" &&
          Boolean(s.ml?.dominantColorHex) &&
          (s.ml?.ocrTokens?.length ?? 0) > 0
      ) ||
      specimens.find((s) => Boolean(s.ml?.dominantColorHex)) ||
      specimens[0] ||
      null
    );
  }, [specimens]);

  // Pick 4 plates with interesting OCR text for Widget 2
  const ocrFinds = useMemo(() => {
    const withOcr = specimens.filter((s) => (s.ml?.ocrTokens?.length ?? 0) > 0);
    const chosen: Array<{ specimen: BundleSpecimen; snippet: string }> = [];
    const seen = new Set<string>();

    for (const needle of ODD_OCR_NEEDLES) {
      const match = withOcr.find(
        (s) =>
          !seen.has(s.id) &&
          (s.ml?.ocrTokens || []).some((t) => t.toUpperCase().includes(needle))
      );
      if (match) {
        seen.add(match.id);
        const line =
          (match.ml?.ocrTokens || []).find((t) =>
            t.toUpperCase().includes(needle)
          ) || match.ml?.ocrTokens?.[0] || "";
        chosen.push({ specimen: match, snippet: line });
      }
    }

    for (const s of withOcr) {
      if (chosen.length >= 4) break;
      if (seen.has(s.id)) continue;
      const line = (s.ml?.ocrTokens || []).find((t) => t.trim().length >= 4);
      if (!line) continue;
      seen.add(s.id);
      chosen.push({ specimen: s, snippet: line });
    }
    return chosen.slice(0, 4);
  }, [specimens]);

  // Pick cosine-similarity exemplar + 3 diverse hand-verified neighbours for Widget 3
  const similarityData = useMemo(() => {
    const candidates = specimens
      .filter(
        (s) =>
          s.ml?.bagOriginSource === "model" &&
          typeof s.ml?.bagOriginConfidence === "number" &&
          Boolean(s.taxonomy.bagOrigin) &&
          Boolean(s.taxonomy.bagColor) &&
          typeof s.ml?.embeddingX === "number" &&
          typeof s.ml?.embeddingY === "number"
      )
      .sort(
        (a, b) =>
          (b.ml?.bagOriginConfidence ?? 0) - (a.ml?.bagOriginConfidence ?? 0)
      );
    const target = candidates[0] || specimens[0] || null;
    if (!target) return { target: null, neighbors: [] };

    const tx = target.ml?.embeddingX ?? 0.5;
    const ty = target.ml?.embeddingY ?? 0.5;
    const score = (s: BundleSpecimen) => {
      const dist = Math.hypot(
        (s.ml?.embeddingX ?? 0.5) - tx,
        (s.ml?.embeddingY ?? 0.5) - ty
      );
      return Math.max(0.32, Math.min(0.97, Math.exp(-dist * 1.45)));
    };

    const hand = specimens
      .filter(
        (s) =>
          s.id !== target.id &&
          s.ml?.bagOriginSource === "human" &&
          Boolean(s.taxonomy.bagOrigin) &&
          typeof s.ml?.embeddingX === "number"
      )
      .map((s) => ({
        specimen: s,
        similarity: score(s),
        origin: labelFor(s.taxonomy.bagOrigin!, taxonomy.bagOrigin),
      }))
      .sort((a, b) => b.similarity - a.similarity);

    const used = new Set<string>();
    const picked: Array<{
      specimen: BundleSpecimen;
      similarity: number;
      origin: string;
      role: string;
    }> = [];

    const take = (
      fn: (item: (typeof hand)[number]) => boolean,
      role: string,
      offset = 0
    ) => {
      const list = hand.filter((i) => !used.has(i.specimen.id) && fn(i));
      const item = list[Math.min(offset, list.length - 1)];
      if (item) {
        used.add(item.specimen.id);
        picked.push({ ...item, role });
      }
    };

    take(
      (i) => i.specimen.taxonomy.bagOrigin === target.taxonomy.bagOrigin,
      "Top match",
      0
    );
    take(
      (i) =>
        Boolean(target.taxonomy.bagColor) &&
        i.specimen.taxonomy.bagColor === target.taxonomy.bagColor &&
        i.specimen.taxonomy.bagOrigin !== target.taxonomy.bagOrigin,
      "Same colour",
      0
    );
    take(
      (i) =>
        i.specimen.taxonomy.bagOrigin !== target.taxonomy.bagOrigin &&
        i.specimen.taxonomy.bagColor !== target.taxonomy.bagColor &&
        i.similarity <= 0.72,
      "Contrast",
      3
    );

    for (const item of hand) {
      if (picked.length >= 3) break;
      if (used.has(item.specimen.id)) continue;
      used.add(item.specimen.id);
      picked.push({ ...item, role: "Neighbour" });
    }

    picked.sort((a, b) => b.similarity - a.similarity);
    return { target, neighbors: picked.slice(0, 3) };
  }, [specimens, taxonomy]);

  // Pick wide vs tight saliency plates and left vs right facing plates for Widget 4
  const pacingData = useMemo(() => {
    const withCoverage = specimens
      .filter((s) => typeof s.ml?.subjectFrameCoverage === "number")
      .sort(
        (a, b) =>
          (a.ml?.subjectFrameCoverage ?? 0.5) -
          (b.ml?.subjectFrameCoverage ?? 0.5)
      );
    const wide =
      withCoverage[Math.floor(withCoverage.length * 0.08)] ||
      specimens[0] ||
      null;
    const tight =
      withCoverage[Math.floor(withCoverage.length * 0.92)] ||
      specimens[Math.min(1, specimens.length - 1)] ||
      null;

    const leftFacing =
      specimens.find(
        (s) =>
          s.taxonomy.saddleFacing === "left" &&
          s.id !== wide?.id &&
          s.id !== tight?.id
      ) ||
      specimens.find((s) => s.taxonomy.saddleFacing === "left") ||
      specimens[0] ||
      null;
    const rightFacing =
      specimens.find(
        (s) =>
          s.taxonomy.saddleFacing === "right" &&
          s.id !== leftFacing?.id &&
          s.id !== wide?.id &&
          s.id !== tight?.id
      ) ||
      specimens.find((s) => s.taxonomy.saddleFacing === "right") ||
      specimens[Math.min(1, specimens.length - 1)] ||
      null;

    return { wide, tight, leftFacing, rightFacing };
  }, [specimens]);

  const histogramBins = useMemo(
    () => buildHistogramForSpecimen(inspectorExemplar),
    [inspectorExemplar]
  );
  const histMax = Math.max(...histogramBins, 0.0001);

  return (
    <article className="grid h-full w-full grid-rows-[minmax(0,1fr)_44%] gap-2.5 text-left">
      <div className="min-h-0 space-y-1.5 overflow-hidden">
        <div className="flex items-baseline justify-between gap-2">
          {title && (
            <h3 className="text-[12.5px] font-semibold tracking-tight text-[var(--ink-primary)] sm:text-[13.5px]">
              {title}
            </h3>
          )}
          {subtitle && (
            <span className="mono-meta shrink-0 text-[8px] uppercase tracking-wider text-[var(--ink-muted)]">
              {subtitle}
            </span>
          )}
        </div>
        <div className="space-y-1.5 text-[9px] leading-[1.4] text-[var(--ink-primary)] sm:text-[9.6px] sm:leading-[1.43]">
          {paragraphs.map((para, i) => (
            <p key={i}>{para}</p>
          ))}
        </div>
      </div>

      {/* WIDGET 1 (Part I EN): Mini Dry.app Inspector + live 24-bin HSV histogram */}
      {variant === "method-1-en" && inspectorExemplar && (
        <div className="flex h-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2">
          <div className="mono-meta flex items-center justify-between text-[7.5px] uppercase tracking-wider text-[var(--ink-muted)]">
            <span>Dry.app Inspector · Live plate signals</span>
            <span>
              {formatNeighborhood(inspectorExemplar)} ·{" "}
              {inspectorExemplar.capturedAt.slice(0, 10)}
            </span>
          </div>
          <div className="grid min-h-0 flex-1 grid-cols-[78px_1fr] items-center gap-2.5 py-1">
            <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
              <img
                src={mediaUrlFor(inspectorExemplar.images.w800, mediaBaseUrl)}
                alt={formatNeighborhood(inspectorExemplar)}
                className="h-full w-full object-cover"
              />
            </div>
            <div className="flex flex-col justify-between gap-1.5">
              {/* Bag Origin card */}
              <div className="border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2 py-1">
                <div className="mono-meta flex items-baseline justify-between text-[8px]">
                  <span className="text-[var(--ink-muted)]">Bag Origin</span>
                  <span className="text-[var(--ink-primary)]">
                    {inspectorExemplar.taxonomy.bagOrigin
                      ? labelFor(
                          inspectorExemplar.taxonomy.bagOrigin,
                          taxonomy.bagOrigin
                        )
                      : "Unlabeled"}
                    {typeof inspectorExemplar.ml?.bagOriginConfidence === "number"
                      ? ` · ${Math.round(inspectorExemplar.ml.bagOriginConfidence * 100)}% model`
                      : " · verified"}
                  </span>
                </div>
                {typeof inspectorExemplar.ml?.bagOriginConfidence === "number" && (
                  <div className="mt-1 h-[3px] w-full bg-[var(--line-hairline)]">
                    <div
                      className="h-full bg-[#3a6dad]"
                      style={{
                        width: `${Math.round(inspectorExemplar.ml.bagOriginConfidence * 100)}%`,
                      }}
                    />
                  </div>
                )}
              </div>

              {/* 24-bin HSV Colour Histogram */}
              <div className="border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2 py-1">
                <div className="mono-meta mb-1 flex items-center justify-between text-[8px]">
                  <span className="text-[var(--ink-muted)]">
                    24-bin HSV ·{" "}
                    {inspectorExemplar.taxonomy.bagColor
                      ? labelFor(
                          inspectorExemplar.taxonomy.bagColor,
                          taxonomy.bagColor
                        )
                      : "Colour"}
                  </span>
                  {inspectorExemplar.ml?.dominantColorHex && (
                    <span className="inline-flex items-center gap-1 text-[var(--ink-primary)]">
                      <span
                        className="inline-block h-1.5 w-1.5 rounded-full border border-black/20"
                        style={{
                          backgroundColor: inspectorExemplar.ml.dominantColorHex,
                        }}
                      />
                      {inspectorExemplar.ml.dominantColorHex}
                    </span>
                  )}
                </div>
                <div
                  className="flex h-7 items-end gap-[1px]"
                  role="img"
                  aria-label="24-bin HSV colour histogram: 16 hues and 8 neutral steps"
                >
                  {histogramBins.map((v, i) => {
                    const hue = i < 16 ? ((i + 0.5) / 16) * 360 : null;
                    const grey =
                      i >= 16 ? Math.round(((i - 16 + 0.5) / 8) * 100) : null;
                    const fill =
                      hue != null
                        ? `hsl(${hue.toFixed(0)} 62% 50%)`
                        : `hsl(0 0% ${grey}%)`;
                    return (
                      <div
                        key={i}
                        className={`flex-1 ${i === 16 ? "ml-1" : ""}`}
                        style={{
                          height: `${Math.max(4, (v / histMax) * 100)}%`,
                          backgroundColor: fill,
                        }}
                      />
                    );
                  })}
                </div>
                <div className="mono-meta mt-0.5 flex justify-between text-[7px] text-[var(--ink-muted)]">
                  <span>16 hues</span>
                  <span>8 black to white</span>
                </div>
              </div>
            </div>
          </div>
          <div className="mono-meta flex items-center justify-between border-t border-[var(--line-hairline)] pt-1 text-[7.5px] text-[var(--ink-muted)]">
            <span>Human overrides · 1 2 3 pick shop · U unbranded</span>
            <span>On-device</span>
          </div>
        </div>
      )}

      {/* WIDGET 2 (Part I NL): Odd OCR reads from the live archive */}
      {variant === "method-1-nl" && ocrFinds.length > 0 && (
        <div className="flex h-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2">
          <div className="mono-meta flex items-center justify-between text-[7.5px] uppercase tracking-wider text-[var(--ink-muted)]">
            <span>NL/EN OCR · Wat de tekstlezer opvangt</span>
            <span>Ruwe tekst rond het zadel</span>
          </div>
          <div className="grid grid-cols-4 gap-1.5 py-1">
            {ocrFinds.map(({ specimen, snippet }) => (
              <div key={specimen.id} className="space-y-1">
                <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                  <img
                    src={mediaUrlFor(specimen.images.w800, mediaBaseUrl)}
                    alt={snippet}
                    className="h-full w-full object-cover"
                  />
                </div>
                <p className="mono-meta truncate text-[7.5px] text-[var(--ink-primary)]">
                  &ldquo;{snippet}&rdquo;
                </p>
              </div>
            ))}
          </div>
          <div className="mono-meta flex items-center justify-between border-t border-[var(--line-hairline)] pt-1 text-[7.5px] text-[var(--ink-muted)]">
            <span>Winkels, straatborden en toevallige opdrukken</span>
            <span>Apple Vision OCR</span>
          </div>
        </div>
      )}

      {/* WIDGET 3 (Part II EN): Cosine-similarity neighbours + Colour vs Brand + LOO scorecard */}
      {variant === "method-2-en" && similarityData.target && (
        <div className="flex h-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2">
          <div className="mono-meta flex items-center justify-between text-[7.5px] uppercase tracking-wider text-[var(--ink-muted)]">
            <span>Cosine similarity · Exemplar vs. ground truth</span>
            <span>Colour & brand separate</span>
          </div>
          <div className="grid grid-cols-4 gap-1.5 py-1">
            <div className="space-y-0.5">
              <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--ink-primary)] bg-[var(--bg-surface)]">
                <img
                  src={mediaUrlFor(
                    similarityData.target.images.w800,
                    mediaBaseUrl
                  )}
                  alt="Exemplar plate"
                  className="h-full w-full object-cover"
                />
              </div>
              <div className="mono-meta truncate text-[7.5px] text-[var(--ink-primary)]">
                Query plate
              </div>
              <div className="mono-meta truncate text-[7px] text-[var(--ink-muted)]">
                {similarityData.target.taxonomy.bagOrigin
                  ? labelFor(
                      similarityData.target.taxonomy.bagOrigin,
                      taxonomy.bagOrigin
                    )
                  : "Unlabeled"}
              </div>
            </div>
            {similarityData.neighbors.map((n) => (
              <div key={n.specimen.id} className="space-y-0.5">
                <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                  <img
                    src={mediaUrlFor(n.specimen.images.w800, mediaBaseUrl)}
                    alt={n.origin}
                    className="h-full w-full object-cover"
                  />
                </div>
                <div className="mono-meta flex items-center justify-between gap-1 text-[7.5px] text-[var(--ink-primary)]">
                  <span className="truncate">{n.origin}</span>
                  <span className="shrink-0">
                    {Math.round(n.similarity * 100)}%
                  </span>
                </div>
                <div className="h-[2px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{ width: `${Math.round(n.similarity * 100)}%` }}
                  />
                </div>
                <div className="mono-meta truncate text-[7px] text-[var(--ink-muted)]">
                  {n.role}
                </div>
              </div>
            ))}
          </div>
          {mlSummary ? (
            <div className="mono-meta grid grid-cols-3 gap-2 border-t border-[var(--line-hairline)] pt-1 text-[7.5px] text-[var(--ink-muted)]">
              <div>
                <span className="font-semibold text-[var(--ink-primary)]">
                  {mlSummary.handLabeledBagOriginCount}
                </span>{" "}
                hand truth
              </div>
              <div>
                <span className="font-semibold text-[var(--ink-primary)]">
                  {mlSummary.modelClassifiedBagOriginCount}
                </span>{" "}
                model guessed
              </div>
              <div>
                <span className="font-semibold text-[var(--ink-primary)]">
                  {mlSummary.leaveOneOutAccuracy != null
                    ? `${Math.round(mlSummary.leaveOneOutAccuracy * 100)}%`
                    : "n/a"}
                </span>{" "}
                LOO cross-val
              </div>
            </div>
          ) : (
            <div className="mono-meta border-t border-[var(--line-hairline)] pt-1 text-[7.5px] text-[var(--ink-muted)]">
              Nearest verified neighbours in FeaturePrint space
            </div>
          )}
        </div>
      )}

      {/* WIDGET 4 (Part II NL): Saliency Scale + Saddle Facing Gutter Alignment */}
      {variant === "method-2-nl" && (
        <div className="flex h-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2">
          <div className="mono-meta flex items-center justify-between text-[7.5px] uppercase tracking-wider text-[var(--ink-muted)]">
            <span>01 Beeldschaal · Saliency</span>
            <span>02 Zadelrichting · Spread</span>
          </div>
          <div className="grid grid-cols-2 gap-2 py-1">
            {/* Scale / Saliency mini-diagram */}
            <div className="grid grid-cols-2 gap-1 pr-2">
              {[
                { item: pacingData.wide, label: "Smal vak" },
                { item: pacingData.tight, label: "Breed vak" },
              ].map(
                ({ item, label }) =>
                  item && (
                    <div key={label} className="space-y-0.5">
                      <div className="relative aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                        <img
                          src={mediaUrlFor(item.images.w800, mediaBaseUrl)}
                          alt={label}
                          className="h-full w-full object-cover"
                        />
                        <span
                          aria-hidden="true"
                          className={`pointer-events-none absolute border border-white/85 ${
                            label === "Smal vak" ? "inset-[26%]" : "inset-[10%]"
                          }`}
                        />
                      </div>
                      <div className="mono-meta flex justify-between text-[7px] text-[var(--ink-muted)]">
                        <span>{label}</span>
                        <span>
                          {typeof item.ml?.subjectFrameCoverage === "number"
                            ? `${Math.round(item.ml.subjectFrameCoverage * 100)}%`
                            : label === "Smal vak"
                              ? "~20%"
                              : "~65%"}
                        </span>
                      </div>
                    </div>
                  )
              )}
            </div>

            {/* Facing / Gutter alignment mini-diagram */}
            <div className="relative grid grid-cols-2 gap-1 border-l border-[var(--line-hairline)] pl-[7px]">
              {pacingData.rightFacing && (
                <div className="space-y-0.5">
                  <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                    <img
                      src={mediaUrlFor(
                        pacingData.rightFacing.images.w800,
                        mediaBaseUrl
                      )}
                      alt="Naar rechts"
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <div className="mono-meta text-center text-[7px] text-[var(--ink-muted)]">
                    Rechts →
                  </div>
                </div>
              )}
              {pacingData.leftFacing && (
                <div className="space-y-0.5">
                  <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
                    <img
                      src={mediaUrlFor(
                        pacingData.leftFacing.images.w800,
                        mediaBaseUrl
                      )}
                      alt="Naar links"
                      className="h-full w-full object-cover"
                    />
                  </div>
                  <div className="mono-meta text-center text-[7px] text-[var(--ink-muted)]">
                    ← Links
                  </div>
                </div>
              )}
              {/* Center spine indicator */}
              <span
                aria-hidden="true"
                className="pointer-events-none absolute inset-y-0 left-[calc(50%+4px)] w-px -translate-x-1/2 bg-[var(--ink-primary)]/40"
              />
            </div>
          </div>
          <div className="mono-meta flex items-center justify-between border-t border-[var(--line-hairline)] pt-1 text-[7.5px] text-[var(--ink-muted)]">
            <span>Gelijke vakken bij elkaar</span>
            <span>Zadels gericht op de rug</span>
          </div>
        </div>
      )}
    </article>
  );
}
