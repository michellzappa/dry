"use client";

import { useMemo } from "react";
import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
  formatNeighborhood,
  labelFor,
  timeOfDayFor,
} from "@/lib/format";
import type { BundleMLSummary, BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";

interface BookMapPageProps {
  specimens: BundleSpecimen[];
  title?: string;
  subtitle?: string;
}

/**
 * Print-ready monochrome SVG map of Amsterdam sightings (10m grid).
 * Projects WGS84 coordinates using Amsterdam's latitude cosine scale so
 * aspect ratio matches the city's true proportions with zero tile dependency.
 */
export function BookMapPage({
  specimens,
  title = "Where I spend my days",
  subtitle = "Amsterdam, 10 m grid",
}: BookMapPageProps) {
  const { points, districtTop, mappedCount } = useMemo(() => {
    const withCoords = specimens.filter(
      (s) =>
        typeof s.location.latitude === "number" &&
        typeof s.location.longitude === "number" &&
        !s.location.outsideAmsterdam
    );

    // Group coincident snapped spots so repeated locations get larger dots.
    const spotMap = new Map<
      string,
      { lat: number; lon: number; count: number; color: string | null }
    >();
    const districtCounts = new Map<string, number>();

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
    }

    const spots = [...spotMap.values()];
    if (spots.length === 0) {
      return { points: [], districtTop: [], mappedCount: 0 };
    }

    // Use 2%–98% trimmed bounds so one outlier doesn't crush central Amsterdam.
    const lats = spots.map((p) => p.lat).sort((a, b) => a - b);
    const lons = spots.map((p) => p.lon).sort((a, b) => a - b);
    const loIdx = Math.floor(spots.length * 0.02);
    const hiIdx = Math.max(loIdx, Math.ceil(spots.length * 0.98) - 1);
    const minLat = lats[loIdx];
    const maxLat = lats[hiIdx];
    const minLon = lons[loIdx];
    const maxLon = lons[hiIdx];

    const cosLat = Math.cos((52.37 * Math.PI) / 180);
    const spanX = Math.max(0.002, (maxLon - minLon) * cosLat);
    const spanY = Math.max(0.002, maxLat - minLat);

    const viewW = 360;
    const viewH = 320;
    const pad = 20;
    const scale = Math.min(
      (viewW - pad * 2) / spanX,
      (viewH - pad * 2) / spanY
    );
    const offsetX = (viewW - spanX * scale) / 2;
    const offsetY = (viewH - spanY * scale) / 2;

    const projected = spots
      .filter(
        (p) =>
          p.lat >= minLat - spanY * 0.12 &&
          p.lat <= maxLat + spanY * 0.12 &&
          p.lon >= minLon - (spanX / cosLat) * 0.12 &&
          p.lon <= maxLon + (spanX / cosLat) * 0.12
      )
      .map((p) => ({
        x: offsetX + (p.lon - minLon) * cosLat * scale,
        y: viewH - (offsetY + (p.lat - minLat) * scale),
        r: Math.min(6.5, 1.8 + Math.sqrt(p.count - 1) * 1.4),
        count: p.count,
      }));

    const top = [...districtCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5);

    return {
      points: projected,
      districtTop: top,
      mappedCount: withCoords.length,
    };
  }, [specimens]);

  return (
    <div className="flex h-full w-full flex-col justify-between gap-3">
      <div className="space-y-0.5">
        <p className="meta-label">{subtitle}</p>
        <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
          {title}
        </h3>
      </div>

      <div className="flex flex-1 items-center justify-center border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2">
        <svg
          viewBox="0 0 360 320"
          className="h-full w-full"
          role="img"
          aria-label="Amsterdam sightings scatter map"
        >
          {/* Subtle coordinate crosshair grid */}
          <line
            x1="180"
            y1="12"
            x2="180"
            y2="308"
            stroke="var(--line-hairline)"
            strokeWidth="0.75"
          />
          <line
            x1="12"
            y1="160"
            x2="348"
            y2="160"
            stroke="var(--line-hairline)"
            strokeWidth="0.75"
          />
          {points.map((pt, idx) => (
            <circle
              key={idx}
              cx={pt.x}
              cy={pt.y}
              r={pt.r}
              fill="var(--ink-primary)"
              fillOpacity={pt.count > 1 ? 0.78 : 0.62}
            />
          ))}
        </svg>
      </div>

      <div className="space-y-1.5">
        <div className="mono-meta flex flex-wrap justify-between gap-x-3 gap-y-1 text-[10px] text-[var(--ink-muted)]">
          {districtTop.map(([name, count]) => (
            <span key={name}>
              {name} <strong className="text-[var(--ink-primary)]">{count}</strong>
            </span>
          ))}
        </div>
        <p className="mono-meta text-[10px] text-[var(--ink-muted)]">
          {mappedCount} mapped sightings. Dot size reflects repeated spots.
        </p>
      </div>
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
    <div className="flex h-full w-full flex-col justify-between gap-3 text-left">
      <div className="space-y-0.5">
        <p className="meta-label">
          {subtitle || `${specimens.length} sightings`}
          {stats.dateRange ? ` · ${stats.dateRange}` : ""}
        </p>
        <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
          {title}
        </h3>
      </div>

      <div className="space-y-4">
        {/* Bag origins */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Most seen bags</p>
          <div className="space-y-1">
            {stats.origins.map((row) => (
              <div key={row.label} className="space-y-0.5">
                <div className="flex items-baseline justify-between text-[11px]">
                  <span className="text-[var(--ink-primary)]">{row.label}</span>
                  <span className="mono-meta text-[10px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[3px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{ width: `${Math.max(3, (row.count / maxOrigin) * 100)}%` }}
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
                <div className="flex items-baseline justify-between text-[11px]">
                  <span className="text-[var(--ink-primary)]">{row.label}</span>
                  <span className="mono-meta text-[10px] text-[var(--ink-muted)]">
                    {row.count}
                  </span>
                </div>
                <div className="h-[3px] w-full bg-[var(--line-hairline)]">
                  <div
                    className="h-full bg-[var(--ink-primary)]"
                    style={{ width: `${Math.max(3, (row.count / maxBrand) * 100)}%` }}
                  />
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Time of day */}
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">Time of day</p>
          <div className="grid grid-cols-4 gap-2">
            {stats.times.map((row) => (
              <div key={row.label} className="space-y-1">
                <div className="flex h-8 items-end bg-[var(--bg-paper)] p-0.5">
                  <div
                    className="w-full bg-[var(--ink-primary)]"
                    style={{
                      height: `${Math.max(10, (row.count / maxTime) * 100)}%`,
                    }}
                  />
                </div>
                <div className="mono-meta text-[9px] text-[var(--ink-muted)]">
                  <div>{row.label}</div>
                  <div className="text-[var(--ink-primary)]">{row.count}</div>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Bag color barcode strip */}
      {stats.swatches.length > 0 && (
        <div className="space-y-1">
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
  subtitle = "Color, posture, and 2D similarity",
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

      {/* Posture & facing pills */}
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
