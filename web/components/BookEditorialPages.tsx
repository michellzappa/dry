"use client";

import { useMemo } from "react";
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

interface BookMapPageProps {
  specimens: BundleSpecimen[];
  title?: string;
  subtitle?: string;
}

const TILE_SIZE = 256;
const MAP_ZOOM = 13;

function lonToWorldX(lon: number, zoom: number): number {
  return ((lon + 180) / 360) * TILE_SIZE * 2 ** zoom;
}

function latToWorldY(lat: number, zoom: number): number {
  const rad = (lat * Math.PI) / 180;
  const mercN = Math.log(Math.tan(Math.PI / 4 + rad / 2));
  return ((1 - mercN / Math.PI) / 2) * TILE_SIZE * 2 ** zoom;
}

/**
 * Print-ready Kadaster / PDOK Grijs street & canal map of central Amsterdam
 * (including the IJ waterfront) with exact Web Mercator aligned 10 m sighting dots.
 */
export function BookMapPage({
  specimens,
  title = "Where I spend my days",
  subtitle = "Amsterdam, 10 m grid",
}: BookMapPageProps) {
  const { points, tiles, viewW, viewH, districtTop, mappedCount } = useMemo(() => {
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
    // Frame central Amsterdam generously so the IJ, canal ring, Amstel, and De Pijp are all visible.
    let minLat = 52.350;
    let maxLat = 52.392;
    let minLon = 4.864;
    let maxLon = 4.926;

    if (spots.length >= 10) {
      const lats = spots.map((p) => p.lat).sort((a, b) => a - b);
      const lons = spots.map((p) => p.lon).sort((a, b) => a - b);
      const loIdx = Math.floor(spots.length * 0.02);
      const hiIdx = Math.max(loIdx, Math.ceil(spots.length * 0.98) - 1);
      minLat = Math.min(minLat, lats[loIdx] - 0.004);
      maxLat = Math.max(maxLat, lats[hiIdx] + 0.006);
      minLon = Math.min(minLon, lons[loIdx] - 0.006);
      maxLon = Math.max(maxLon, lons[hiIdx] + 0.006);
    }

    const worldMinX = lonToWorldX(minLon, MAP_ZOOM);
    const worldMaxX = lonToWorldX(maxLon, MAP_ZOOM);
    const worldMinY = latToWorldY(maxLat, MAP_ZOOM); // North is smaller Y
    const worldMaxY = latToWorldY(minLat, MAP_ZOOM);

    const w = Math.max(1, worldMaxX - worldMinX);
    const h = Math.max(1, worldMaxY - worldMinY);

    const minTileX = Math.floor(worldMinX / TILE_SIZE);
    const maxTileX = Math.floor(worldMaxX / TILE_SIZE);
    const minTileY = Math.floor(worldMinY / TILE_SIZE);
    const maxTileY = Math.floor(worldMaxY / TILE_SIZE);

    const tileList: Array<{ key: string; href: string; x: number; y: number }> =
      [];
    for (let tx = minTileX; tx <= maxTileX; tx += 1) {
      for (let ty = minTileY; ty <= maxTileY; ty += 1) {
        tileList.push({
          key: `${MAP_ZOOM}-${tx}-${ty}`,
          href: `https://service.pdok.nl/brt/achtergrondkaart/wmts/v2_0/grijs/EPSG:3857/${MAP_ZOOM}/${tx}/${ty}.png`,
          x: tx * TILE_SIZE - worldMinX,
          y: ty * TILE_SIZE - worldMinY,
        });
      }
    }

    const projected = spots
      .map((p) => ({
        x: lonToWorldX(p.lon, MAP_ZOOM) - worldMinX,
        y: latToWorldY(p.lat, MAP_ZOOM) - worldMinY,
        r: Math.min(8, 2.6 + Math.sqrt(p.count - 1) * 1.6),
        count: p.count,
        color: p.color,
      }))
      .filter((pt) => pt.x >= 0 && pt.x <= w && pt.y >= 0 && pt.y <= h);

    const top = [...districtCounts.entries()]
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5);

    return {
      points: projected,
      tiles: tileList,
      viewW: w,
      viewH: h,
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

      <div className="relative flex min-h-0 flex-1 items-center justify-center overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)]">
        <svg
          viewBox={`0 0 ${viewW.toFixed(1)} ${viewH.toFixed(1)}`}
          preserveAspectRatio="xMidYMid slice"
          className="h-full w-full"
          role="img"
          aria-label="Amsterdam street, canal, and IJ map with electric bike sighting markers"
        >
          {/* Dutch Kadaster / PDOK Grijs basemap tiles (shows the IJ, canals, streets) */}
          <g className="dark:invert dark:brightness-90 dark:contrast-110">
            {tiles.map((tile) => (
              <image
                key={tile.key}
                href={tile.href}
                x={tile.x}
                y={tile.y}
                width={TILE_SIZE}
                height={TILE_SIZE}
              />
            ))}
          </g>

          {/* 10m sighting markers */}
          <g>
            {points.map((pt, idx) => (
              <circle
                key={idx}
                cx={pt.x}
                cy={pt.y}
                r={pt.r}
                fill={pt.color || "var(--ink-primary)"}
                fillOpacity={pt.count > 1 ? 0.92 : 0.86}
                stroke="#ffffff"
                strokeWidth="0.9"
              />
            ))}
          </g>
        </svg>
        <span className="mono-meta pointer-events-none absolute bottom-1 right-1.5 bg-[var(--bg-surface)]/80 px-1 text-[8px] text-[var(--ink-muted)]">
          &copy; Kadaster / PDOK
        </span>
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
  title = "What the model sees",
  subtitle = "Sample cosine similarity & confidence score",
}: BookProcessPageProps) {
  const { exemplar, neighbors } = useMemo(() => {
    const byId = new Map(specimens.map((s) => [s.id, s]));
    const target =
      (mlSummary?.exemplarSpecimenId &&
        byId.get(mlSummary.exemplarSpecimenId)) ||
      specimens.find(
        (s) =>
          s.ml?.bagOriginSource === "model" &&
          typeof s.ml?.bagOriginConfidence === "number"
      ) ||
      specimens[0] ||
      null;

    const matchedNeighbors = (mlSummary?.exemplarNeighbors || [])
      .slice(0, 4)
      .map((n) => ({
        specimen: byId.get(n.specimenId) || null,
        similarity: n.similarity,
        bagOrigin: labelFor(n.bagOrigin, taxonomy.bagOrigin),
      }))
      .filter((n) => n.specimen !== null);

    return { exemplar: target, neighbors: matchedNeighbors };
  }, [specimens, taxonomy, mlSummary]);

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
      ? `${Math.round(exemplar.ml.bagOriginConfidence * 100)}%`
      : exemplar?.ml?.bagOriginSource === "human"
        ? "Ground truth"
        : "n/a";

  return (
    <div className="flex h-full w-full flex-col justify-between gap-3 text-left">
      <div className="space-y-0.5">
        <p className="meta-label">{subtitle}</p>
        <h3 className="text-base font-semibold tracking-tight text-[var(--ink-primary)]">
          {title}
        </h3>
      </div>

      {/* Exemplar plate + live signal readout */}
      {exemplar && (
        <div className="grid grid-cols-[96px_1fr] gap-3 border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-2.5">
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
                {formatNeighborhood(exemplar)} ({exemplar.capturedAt.slice(0, 10)})
              </p>
              <p className="mono-meta text-[9px] text-[var(--ink-muted)]">
                Exemplar plate · Apple Vision FeaturePrint + 24-bin HSV + OCR
              </p>
            </div>
            <dl className="divide-y divide-[var(--line-hairline)] border-t border-[var(--line-hairline)] pt-1">
              <div className="flex justify-between py-0.5">
                <dt className="text-[var(--ink-muted)]">Bag origin</dt>
                <dd className="mono-meta text-[var(--ink-primary)]">
                  {originLabel} ({originConf})
                </dd>
              </div>
              <div className="flex justify-between py-0.5">
                <dt className="text-[var(--ink-muted)]">Bag colour</dt>
                <dd className="mono-meta inline-flex items-center gap-1 text-[var(--ink-primary)]">
                  {exemplar.ml?.dominantColorHex && (
                    <span
                      className="inline-block h-2 w-2 rounded-full border border-[var(--line-hairline)]"
                      style={{ backgroundColor: exemplar.ml.dominantColorHex }}
                    />
                  )}
                  {colorLabel}
                </dd>
              </div>
              <div className="flex justify-between py-0.5">
                <dt className="text-[var(--ink-muted)]">Bike brand</dt>
                <dd className="mono-meta text-[var(--ink-primary)]">
                  {brandLabel}
                </dd>
              </div>
              {exemplar.ml?.ocrTokens && exemplar.ml.ocrTokens.length > 0 && (
                <div className="flex justify-between gap-2 py-0.5">
                  <dt className="shrink-0 text-[var(--ink-muted)]">OCR</dt>
                  <dd className="mono-meta truncate text-[var(--ink-primary)]">
                    {exemplar.ml.ocrTokens.slice(0, 3).join(", ")}
                  </dd>
                </div>
              )}
            </dl>
          </div>
        </div>
      )}

      {/* Nearest neighbors by cosine similarity */}
      {neighbors.length > 0 && (
        <div className="space-y-1.5">
          <p className="meta-label text-[9px]">
            Nearest hand-verified neighbours (cosine similarity)
          </p>
          <div className="grid grid-cols-4 gap-2">
            {neighbors.map((n, idx) => (
              <div key={idx} className="space-y-1">
                <div className="aspect-[4/5] w-full overflow-hidden border border-[var(--line-hairline)] bg-[var(--bg-paper)]">
                  {n.specimen && (
                    <img
                      src={mediaUrlFor(n.specimen.images.w800, mediaBaseUrl)}
                      alt={n.bagOrigin}
                      className="h-full w-full object-cover"
                    />
                  )}
                </div>
                <div className="space-y-0.5">
                  <div className="mono-meta flex justify-between text-[9px]">
                    <span className="truncate text-[var(--ink-muted)]">
                      {n.bagOrigin}
                    </span>
                    <span className="text-[var(--ink-primary)]">
                      {Math.round(n.similarity * 100)}%
                    </span>
                  </div>
                  <div className="h-[2.5px] w-full bg-[var(--line-hairline)]">
                    <div
                      className="h-full bg-[var(--ink-primary)]"
                      style={{ width: `${Math.round(n.similarity * 100)}%` }}
                    />
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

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
