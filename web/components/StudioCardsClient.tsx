"use client";

import { useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { StudioFilterBar } from "@/components/StudioFilterBar";
import { labelFor, mediaUrlFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import siteCopy from "@/lib/site-copy.json";
import {
  DEFAULT_STUDIO_FILTER,
  type StudioFilterState,
  drawCoverImage,
  filterAndSortStudioSpecimens,
  loadCanvasImage,
} from "@/lib/studio-filter";
import { type WeatherDataset, loadWeatherData } from "@/lib/weather";

type CardGridLayout = "1x1" | "2x2" | "3x3" | "4x4";

const LAYOUTS: Array<{ id: CardGridLayout; label: string; cols: number; count: number }> = [
  { id: "1x1", label: "1×1", cols: 1, count: 1 },
  { id: "2x2", label: "2×2", cols: 2, count: 4 },
  { id: "3x3", label: "3×3", cols: 3, count: 9 },
  { id: "4x4", label: "4×4", cols: 4, count: 16 },
];

interface StudioCardsClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  mode?: "postcard" | "post";
}

interface PostcardTheme {
  id: string;
  label: string;
  caption: string;
  layout: CardGridLayout;
  filter: Partial<StudioFilterState>;
}

const POSTCARD_THEMES: PostcardTheme[] = [
  {
    id: "vanmoof-ah-left",
    label: "9 VanMoofs · Appie ←",
    caption: "9 VanMoofs with Albert Heijn bags, facing left · Vol. I",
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
    layout: "3x3",
    filter: { bagOrigin: "jumbo", sort: "strongest" },
  },
  {
    id: "lidl",
    label: "4 Lidl",
    caption: "4 Lidl bags in Amsterdam · Vol. I",
    layout: "2x2",
    filter: { bagOrigin: "lidl", sort: "strongest" },
  },
  {
    id: "dirk",
    label: "4 Dirk red",
    caption: "4 Dirk bags in Amsterdam · Vol. I",
    layout: "2x2",
    filter: { bagOrigin: "dirk", sort: "strongest" },
  },
  {
    id: "dry-days",
    label: "9 Dry days",
    caption: "9 bikes photographed on dry days · Vol. I",
    layout: "3x3",
    filter: { weather: "dry", sort: "strongest" },
  },
  {
    id: "night",
    label: "4 After dark",
    caption: "4 sightings after dark · Vol. I",
    layout: "2x2",
    filter: { timeOfDay: "night", sort: "strongest" },
  },
  {
    id: "riders",
    label: "4 Riders",
    caption: "4 riders on plastic-wrapped saddles · Vol. I",
    layout: "2x2",
    filter: { bikeState: "mounted", sort: "strongest" },
  },
  {
    id: "spectrum",
    label: "16 Colour spectrum",
    caption: "16 bags by colour spectrum · Vol. I",
    layout: "4x4",
    filter: { sort: "color" },
  },
];

const DRY_AMSTERDAM_QR_PATH =
  "M1 1.5h7m1 0h2m2 0h2m4 0h7M1 2.5h1m5 0h1m5 0h2m2 0h1m1 0h1m5 0h1M1 3.5h1m1 0h3m1 0h1m1 0h1m1 0h1m1 0h4m2 0h1m1 0h3m1 0h1M1 4.5h1m1 0h3m1 0h1m2 0h2m2 0h2m3 0h1m1 0h3m1 0h1M1 5.5h1m1 0h3m1 0h1m2 0h2m2 0h2m3 0h1m1 0h3m1 0h1M1 6.5h1m5 0h1m1 0h1m3 0h1m1 0h1m3 0h1m5 0h1M1 7.5h7m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h7M17 8.5h1M1 9.5h1m1 0h1m3 0h2m1 0h1m1 0h1m3 0h1m3 0h1m2 0h1m1 0h1M1 10.5h5m3 0h3m1 0h1m2 0h5m1 0h1m1 0h2M4 11.5h1m2 0h4m1 0h1m1 0h3m1 0h6m1 0h1M3 12.5h1m1 0h1m2 0h1m2 0h1m1 0h1m1 0h2m2 0h2m1 0h1M1 13.5h1m1 0h5m3 0h1m1 0h1m2 0h1m2 0h2m4 0h1M2 14.5h3m1 0h1m2 0h3m1 0h2m1 0h5m3 0h2M1 15.5h2m1 0h2m1 0h2m4 0h2m1 0h1m1 0h1m3 0h2m1 0h1M3 16.5h1m4 0h1m3 0h2m1 0h1m1 0h2m1 0h3M1 17.5h3m1 0h1m1 0h1m2 0h2m2 0h2m1 0h5m2 0h1M9 18.5h2m3 0h1m2 0h1m3 0h1m3 0h1M1 19.5h7m1 0h1m2 0h1m4 0h1m1 0h1m1 0h1m3 0h1M1 20.5h1m5 0h1m2 0h2m2 0h1m1 0h2m3 0h1m2 0h1M1 21.5h1m1 0h3m1 0h1m3 0h4m1 0h6m3 0h1M1 22.5h1m1 0h3m1 0h1m2 0h2m1 0h1m2 0h1m4 0h1m1 0h2M1 23.5h1m1 0h3m1 0h1m1 0h2m2 0h6m1 0h3m1 0h2M1 24.5h1m5 0h1m3 0h3m1 0h1m1 0h5M1 25.5h7m1 0h3m2 0h2m1 0h2m3 0h1m2 0h1";

export function StudioCardsClient({
  taxonomy,
  mediaBaseUrl,
  mode = "postcard",
}: StudioCardsClientProps) {
  const isPostcard = mode === "postcard";
  const { bundle, isLoading } = useLiveArchive();
  const specimens = bundle.specimens;

  const [weatherDataset, setWeatherDataset] = useState<WeatherDataset | null>(null);
  const [filter, setFilter] = useState<StudioFilterState>(DEFAULT_STUDIO_FILTER);
  const [layout, setLayout] = useState<CardGridLayout>("3x3");
  const [activeThemeId, setActiveThemeId] = useState<string | null>(null);
  const [slotOffsets, setSlotOffsets] = useState<Record<number, number>>({});
  const [caption, setCaption] = useState("Vol. I (2024-2026)");

  const applyTheme = (theme: PostcardTheme) => {
    setActiveThemeId(theme.id);
    setLayout(theme.layout);
    setCaption(theme.caption);
    setFilter((prev) => ({
      ...DEFAULT_STUDIO_FILTER,
      highResOnly: prev.highResOnly,
      ...theme.filter,
    }));
  };
  const [includeFooterOnPng, setIncludeFooterOnPng] = useState(true);
  const [isExporting, setIsExporting] = useState(false);
  const [exportStatus, setExportStatus] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    loadWeatherData().then((d) => {
      if (active) setWeatherDataset(d);
    });
    return () => {
      active = false;
    };
  }, []);

  const pool = useMemo(
    () => filterAndSortStudioSpecimens(specimens, filter, weatherDataset),
    [specimens, filter, weatherDataset]
  );

  // Reset manual slot swaps when filter or layout changes
  useEffect(() => {
    setSlotOffsets({});
  }, [filter, layout]);

  const layoutMeta = LAYOUTS.find((l) => l.id === layout) ?? LAYOUTS[2];

  const activePlates = useMemo<BundleSpecimen[]>(() => {
    if (pool.length === 0) return [];
    const chosen: BundleSpecimen[] = [];
    const used = new Set<string>();
    for (let i = 0; i < layoutMeta.count; i += 1) {
      const offset = slotOffsets[i] ?? 0;
      const idx = (i + offset * layoutMeta.count) % pool.length;
      let candidate = pool[idx];
      // Avoid accidental duplicate if pool is larger than layout
      if (used.has(candidate.id) && pool.length > chosen.length) {
        const alt = pool.find((s) => !used.has(s.id));
        if (alt) candidate = alt;
      }
      used.add(candidate.id);
      chosen.push(candidate);
    }
    return chosen;
  }, [pool, layoutMeta.count, slotOffsets]);

  const defaultAutoSubtitle = useMemo(() => {
    const parts: string[] = [];
    if (filter.bagOrigin && filter.bagOrigin !== "__unlabeled__") {
      parts.push(labelFor(filter.bagOrigin, taxonomy.bagOrigin));
    }
    if (filter.bagColor) {
      parts.push(labelFor(filter.bagColor, taxonomy.bagColor));
    }
    if (filter.weather === "dry") parts.push("Dry days");
    if (filter.weather === "rainy") parts.push("Rainy days");
    if (parts.length === 0) return `${pool.length} sightings in Amsterdam`;
    return `${parts.join(" · ")} · ${pool.length} sightings`;
  }, [filter, taxonomy, pool.length]);

  const handleCycleSlot = (slotIdx: number) => {
    if (pool.length <= layoutMeta.count) return;
    setSlotOffsets((prev) => ({
      ...prev,
      [slotIdx]: (prev[slotIdx] ?? 0) + 1,
    }));
  };

  const handleDownloadIgPng = async () => {
    if (activePlates.length === 0 || isExporting) return;
    setIsExporting(true);
    setExportStatus("Rendering 1080×1350 PNG...");
    try {
      const W = 1080;
      const H = 1350;
      const canvas = document.createElement("canvas");
      canvas.width = W;
      canvas.height = H;
      const ctx = canvas.getContext("2d");
      if (!ctx) throw new Error("Canvas unavailable");

      // Paper background matching Dry style guide
      ctx.fillStyle = "#f4f3ef";
      ctx.fillRect(0, 0, W, H);

      const pad = 44;
      const footerH = includeFooterOnPng ? 52 : 0;
      const availW = W - pad * 2;
      const availH = H - pad * 2 - footerH;
      const cols = layoutMeta.cols;
      const gap = cols === 1 ? 0 : cols === 2 ? 16 : cols === 3 ? 12 : 10;

      // Fit exact 4:5 cells cleanly inside availW x availH
      const cellW = Math.floor((availW - gap * (cols - 1)) / cols);
      const cellH = Math.floor(cellW * 1.25);
      const totalH = cellH * cols + gap * (cols - 1);
      const scale = totalH > availH ? availH / totalH : 1;
      const drawCellW = Math.floor(cellW * scale);
      const drawCellH = Math.floor(cellH * scale);
      const drawTotalW = drawCellW * cols + gap * (cols - 1);
      const drawTotalH = drawCellH * cols + gap * (cols - 1);
      const startX = Math.floor((W - drawTotalW) / 2);
      const startY = Math.floor(pad + (availH - drawTotalH) / 2);

      const urls = activePlates.map((s) =>
        mediaUrlFor(cols <= 2 ? s.images.w1600 : s.images.w800, mediaBaseUrl)
      );
      const imgs = await Promise.all(urls.map(loadCanvasImage));

      for (let i = 0; i < imgs.length; i += 1) {
        const r = Math.floor(i / cols);
        const c = i % cols;
        const x = startX + c * (drawCellW + gap);
        const y = startY + r * (drawCellH + gap);
        drawCoverImage(ctx, imgs[i], x, y, drawCellW, drawCellH);
        ctx.strokeStyle = "rgba(17, 17, 17, 0.12)";
        ctx.lineWidth = 1;
        ctx.strokeRect(x + 0.5, y + 0.5, drawCellW - 1, drawCellH - 1);
      }

      if (includeFooterOnPng) {
        ctx.fillStyle = "#5a5a5a";
        ctx.font = "500 22px ui-monospace, SFMono-Regular, Menlo, monospace";
        ctx.textBaseline = "middle";
        const footerY = H - pad / 2 - footerH / 2 + 8;
        ctx.textAlign = "left";
        ctx.fillText(caption.trim() || defaultAutoSubtitle, startX, footerY);
        ctx.textAlign = "right";
        ctx.fillText("dry.amsterdam  ·  @dry.ams", startX + drawTotalW, footerY);
      }

      const blob = await new Promise<Blob | null>((resolve) =>
        canvas.toBlob(resolve, "image/png")
      );
      if (!blob) throw new Error("Failed to encode PNG");
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      const slug = filter.bagOrigin || filter.bagColor || "amsterdam";
      a.href = url;
      a.download = `dry-${slug}-${layout}-1080x1350.png`;
      a.click();
      URL.revokeObjectURL(url);
      setExportStatus("Downloaded 1080×1350 PNG.");
    } catch (err) {
      setExportStatus(
        err instanceof Error ? err.message : "Could not render PNG."
      );
    } finally {
      setIsExporting(false);
    }
  };

  if (isLoading && specimens.length === 0) {
    return (
      <p className="text-sm text-[var(--ink-muted)]">Loading live archive...</p>
    );
  }

  return (
    <div className="space-y-6">
      {/* 1-click Postcard themes */}
      <div className="no-print flex flex-wrap items-center gap-1.5">
        <span className="meta-label mr-1">Theme</span>
        {POSTCARD_THEMES.map((theme) => (
          <button
            key={theme.id}
            type="button"
            className="choice"
            data-active={activeThemeId === theme.id ? "true" : "false"}
            onClick={() => applyTheme(theme)}
          >
            {theme.label}
          </button>
        ))}
      </div>

      <StudioFilterBar
        taxonomy={taxonomy}
        specimens={specimens}
        matchedCount={pool.length}
        filter={filter}
        onChange={(next) => {
          setActiveThemeId(null);
          setFilter(next);
        }}
      />

      {/* Layout + export controls */}
      <div className="no-print flex flex-wrap items-center justify-between gap-3 border-b border-[var(--line-hairline)] pb-3">
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="meta-label mr-1">Grid</span>
          {LAYOUTS.map((l) => (
            <button
              key={l.id}
              type="button"
              className="choice"
              data-active={layout === l.id ? "true" : "false"}
              onClick={() => setLayout(l.id)}
            >
              {l.label}
            </button>
          ))}
          <button
            type="button"
            className="toggle ml-2"
            aria-pressed={includeFooterOnPng}
            onClick={() => setIncludeFooterOnPng((v) => !v)}
          >
            Footer on PNG
          </button>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {isPostcard ? (
            <>
              <button
                type="button"
                className="action"
                disabled={activePlates.length === 0}
                onClick={() => window.print()}
              >
                Print A6 Postcard PDF
              </button>
              <button
                type="button"
                className="choice"
                disabled={isExporting || activePlates.length === 0}
                onClick={handleDownloadIgPng}
              >
                {isExporting ? "Rendering..." : "Download Front PNG"}
              </button>
            </>
          ) : (
            <button
              type="button"
              className="action"
              disabled={isExporting || activePlates.length === 0}
              onClick={handleDownloadIgPng}
            >
              {isExporting ? "Rendering..." : "Download 1080×1350 PNG"}
            </button>
          )}
        </div>
      </div>

      {/* Editable caption line */}
      <div className="no-print flex flex-wrap items-center gap-3">
        <label className="meta-label shrink-0" htmlFor="studio-card-caption">
          Card caption
        </label>
        <input
          id="studio-card-caption"
          type="text"
          value={caption}
          onChange={(e) => setCaption(e.target.value)}
          placeholder={defaultAutoSubtitle}
          className="index-input max-w-md text-xs"
        />
        {exportStatus && (
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {exportStatus}
          </span>
        )}
      </div>

      {/* Live front (+ A6 postcard back in postcard mode) */}
      <div className={isPostcard ? "grid gap-6 lg:grid-cols-2" : "mx-auto max-w-xl"}>
        {/* FRONT (4:5 / A6 portrait) */}
        <div className="space-y-2">
          <p className="no-print meta-label">
            {isPostcard ? "Front (click any plate to swap)" : "1080×1350 IG Grid (click any plate to swap)"}
          </p>
          <div className="postcard-print-page flex aspect-[4/5] w-full flex-col justify-between border border-[var(--line-hairline)] bg-[#f4f3ef] p-4 text-[#111111] sm:p-6">
            <div
              className={`grid flex-1 items-center content-center ${
                layout === "1x1"
                  ? "grid-cols-1"
                  : layout === "2x2"
                    ? "grid-cols-2 gap-2.5"
                    : layout === "3x3"
                      ? "grid-cols-3 gap-1.5"
                      : "grid-cols-4 gap-1"
              }`}
            >
              {activePlates.map((specimen, idx) => (
                <button
                  key={`${specimen.id}-${idx}`}
                  type="button"
                  onClick={() => handleCycleSlot(idx)}
                  title="Click to swap plate"
                  className="group relative aspect-[4/5] w-full overflow-hidden border border-black/10 bg-[#e9e8e3] text-left focus:outline-none focus:ring-1 focus:ring-black"
                >
                  <img
                    src={mediaUrlFor(
                      layoutMeta.cols <= 2 ? specimen.images.w1600 : specimen.images.w800,
                      mediaBaseUrl
                    )}
                    alt={specimen.taxonomy.bagOrigin || "Dry Amsterdam specimen"}
                    className="h-full w-full object-cover transition-opacity group-hover:opacity-85"
                  />
                </button>
              ))}
            </div>
            {includeFooterOnPng && (
              <div className="mono-meta mt-3 flex items-baseline justify-between gap-2 text-[9px] text-[#5a5a5a]">
                <span className="truncate">{caption || defaultAutoSubtitle}</span>
                <span className="shrink-0">dry.amsterdam · @dry.ams</span>
              </div>
            )}
          </div>
        </div>

        {/* BACK (Classic Swiss A6 Postcard Back) */}
        {isPostcard && (
        <div className="space-y-2">
          <p className="no-print meta-label">A6 Postcard back (prints as page 2)</p>
          <div className="postcard-print-page flex aspect-[148/105] w-full flex-col justify-between border border-[var(--line-hairline)] bg-[#f4f3ef] p-5 text-[#111111] sm:p-7">
            <div className="grid h-full grid-cols-[1fr_1px_1fr] gap-5">
              {/* Left message & colophon side */}
              <div className="flex flex-col justify-between">
                <div className="space-y-1">
                  <p className="text-xs font-semibold tracking-tight">
                    {siteCopy.siteName}
                  </p>
                  <p className="mono-meta text-[9px] text-[#5a5a5a]">
                    {caption || defaultAutoSubtitle}
                  </p>
                </div>
                <div className="flex items-end gap-2.5">
                  <svg
                    xmlns="http://www.w3.org/2000/svg"
                    viewBox="0 0 27 27"
                    shapeRendering="crispEdges"
                    className="h-11 w-11 shrink-0 border border-black/15 bg-white"
                    role="img"
                    aria-label="QR code for https://dry.amsterdam"
                  >
                    <path fill="#ffffff" d="M0 0h27v27H0z" />
                    <path stroke="#111111" d={DRY_AMSTERDAM_QR_PATH} />
                  </svg>
                  <div className="mono-meta space-y-0.5 text-[8px] leading-snug text-[#5a5a5a]">
                    <p>Electric bikes in Amsterdam with plastic bags over their saddles.</p>
                    <p className="pt-0.5 text-[#111111]">
                      dry.amsterdam · @dry.ams
                    </p>
                  </div>
                </div>
              </div>

              {/* Center divider */}
              <div className="h-full w-px bg-black/15" />

              {/* Right stamp + address lines */}
              <div className="flex flex-col justify-between">
                <div className="flex justify-end">
                  <div className="mono-meta flex h-12 w-10 items-center justify-center border border-black/25 text-center text-[7px] uppercase tracking-widest text-[#6b6b6b]">
                    Stamp
                  </div>
                </div>
                <div className="space-y-4 pb-2">
                  <div className="h-px w-full bg-black/25" />
                  <div className="h-px w-full bg-black/25" />
                  <div className="h-px w-full bg-black/25" />
                  <div className="h-px w-2/3 bg-black/25" />
                </div>
              </div>
            </div>
          </div>
        </div>
        )}
      </div>

      {/* Print CSS for clean 2-page A6 postcard export */}
      <style jsx global>{`
        @media print {
          @page {
            size: 105mm 148mm;
            margin: 0;
          }
          body * {
            visibility: hidden;
          }
          .postcard-print-page,
          .postcard-print-page * {
            visibility: visible;
          }
          .postcard-print-page {
            page-break-after: always;
            border: none !important;
          }
        }
      `}</style>
    </div>
  );
}
