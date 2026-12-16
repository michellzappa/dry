"use client";

import { useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { StudioFilterBar } from "@/components/StudioFilterBar";
import { IndexSelect } from "@/components/ui/IndexSelect";
import { labelFor, mediaUrlFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import siteCopy from "@/lib/site-copy.json";
import {
  DEFAULT_STUDIO_FILTER,
  STUDIO_THEMES,
  type StudioFilterState,
  type StudioThemePreset,
  drawCoverImage,
  filterAndSortStudioSpecimens,
  generateInstagramCaption,
  loadCanvasImage,
} from "@/lib/studio-filter";
import {
  type StudioGrid,
  type StudioGridSize,
  buildStudioGrids,
} from "@/lib/studio-grids";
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
  mode?: "postcard" | "post" | "print";
}

/** Export canvas per mode. Prints are 40×50 cm at 300 dpi. */
const EXPORT_SIZE = {
  postcard: { w: 1080, h: 1350 },
  post: { w: 1080, h: 1350 },
  print: { w: 4724, h: 5906 },
} as const;

const DRY_AMSTERDAM_QR_PATH =
  "M1 1.5h7m1 0h2m2 0h2m4 0h7M1 2.5h1m5 0h1m5 0h2m2 0h1m1 0h1m5 0h1M1 3.5h1m1 0h3m1 0h1m1 0h1m1 0h1m1 0h4m2 0h1m1 0h3m1 0h1M1 4.5h1m1 0h3m1 0h1m2 0h2m2 0h2m3 0h1m1 0h3m1 0h1M1 5.5h1m1 0h3m1 0h1m2 0h2m2 0h2m3 0h1m1 0h3m1 0h1M1 6.5h1m5 0h1m1 0h1m3 0h1m1 0h1m3 0h1m5 0h1M1 7.5h7m1 0h1m1 0h1m1 0h1m1 0h1m1 0h1m1 0h7M17 8.5h1M1 9.5h1m1 0h1m3 0h2m1 0h1m1 0h1m3 0h1m3 0h1m2 0h1m1 0h1M1 10.5h5m3 0h3m1 0h1m2 0h5m1 0h1m1 0h2M4 11.5h1m2 0h4m1 0h1m1 0h3m1 0h6m1 0h1M3 12.5h1m1 0h1m2 0h1m2 0h1m1 0h1m1 0h2m2 0h2m1 0h1M1 13.5h1m1 0h5m3 0h1m1 0h1m2 0h1m2 0h2m4 0h1M2 14.5h3m1 0h1m2 0h3m1 0h2m1 0h5m3 0h2M1 15.5h2m1 0h2m1 0h2m4 0h2m1 0h1m1 0h1m3 0h2m1 0h1M3 16.5h1m4 0h1m3 0h2m1 0h1m1 0h2m1 0h3M1 17.5h3m1 0h1m1 0h1m2 0h2m2 0h2m1 0h5m2 0h1M9 18.5h2m3 0h1m2 0h1m3 0h1m3 0h1M1 19.5h7m1 0h1m2 0h1m4 0h1m1 0h1m1 0h1m3 0h1M1 20.5h1m5 0h1m2 0h2m2 0h1m1 0h2m3 0h1m2 0h1M1 21.5h1m1 0h3m1 0h1m3 0h4m1 0h6m3 0h1M1 22.5h1m1 0h3m1 0h1m2 0h2m1 0h1m2 0h1m4 0h1m1 0h2M1 23.5h1m1 0h3m1 0h1m1 0h2m2 0h6m1 0h3m1 0h2M1 24.5h1m5 0h1m3 0h3m1 0h1m1 0h5M1 25.5h7m1 0h3m2 0h2m1 0h2m3 0h1m2 0h1";

export function StudioCardsClient({
  taxonomy,
  mediaBaseUrl,
  mode = "postcard",
}: StudioCardsClientProps) {
  const isPostcard = mode === "postcard";
  const isPrint = mode === "print";
  const hasFooter = isPostcard || isPrint;
  const { bundle, isLoading } = useLiveArchive();
  const specimens = bundle.specimens;

  const [weatherDataset, setWeatherDataset] = useState<WeatherDataset | null>(null);
  const [filter, setFilter] = useState<StudioFilterState>(DEFAULT_STUDIO_FILTER);
  const [layout, setLayout] = useState<CardGridLayout>("3x3");
  const [activeThemeId, setActiveThemeId] = useState<string | null>(null);
  const [activeGridId, setActiveGridId] = useState<string | null>(null);
  const [slotOffsets, setSlotOffsets] = useState<Record<number, number>>({});
  const [caption, setCaption] = useState("Vol. I (2024-2026)");
  const [igCaptionVariant, setIgCaptionVariant] = useState(0);
  const [igCaptionText, setIgCaptionText] = useState("");
  const [copiedCaption, setCopiedCaption] = useState(false);

  const applyTheme = (theme: StudioThemePreset) => {
    setActiveThemeId(theme.id);
    setActiveGridId(null);
    setLayout(theme.layout);
    setCaption(theme.caption);
    setFilter((prev) => ({
      ...DEFAULT_STUDIO_FILTER,
      highResOnly: prev.highResOnly,
      ...theme.filter,
    }));
  };
  const [includeFooterOnPng, setIncludeFooterOnPng] = useState(isPostcard);
  const exportSize = EXPORT_SIZE[mode];
  const [isExporting, setIsExporting] = useState(false);
  const [isSendingToMurmur, setIsSendingToMurmur] = useState(false);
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

  const grids = useMemo<StudioGrid[]>(
    () =>
      layoutMeta.count > 1
        ? buildStudioGrids(specimens, layoutMeta.count as StudioGridSize, taxonomy)
        : [],
    [specimens, layoutMeta.count, taxonomy]
  );
  const activeGrid = grids.find((g) => g.id === activeGridId) ?? null;
  const gridFamilyCount = useMemo(
    () => new Set(grids.map((g) => g.familyKey)).size,
    [grids]
  );

  const applyGrid = (grid: StudioGrid | null) => {
    setActiveGridId(grid?.id ?? null);
    if (!grid) return;
    setActiveThemeId(null);
    setFilter((prev) => ({
      ...DEFAULT_STUDIO_FILTER,
      highResOnly: prev.highResOnly,
      ...grid.filter,
    }));
  };

  const stepGrid = (delta: number) => {
    if (grids.length === 0) return;
    const idx = activeGrid ? grids.indexOf(activeGrid) : -1;
    const next = (idx + delta + grids.length) % grids.length;
    applyGrid(grids[next]);
  };

  const changeLayout = (next: CardGridLayout) => {
    setLayout(next);
    const nextMeta = LAYOUTS.find((l) => l.id === next);
    if (!activeGrid || !nextMeta || nextMeta.count === 1) {
      setActiveGridId(null);
      return;
    }
    // Keep the same family in the new size when it still fills a grid.
    const sameFamily = buildStudioGrids(
      specimens,
      nextMeta.count as StudioGridSize,
      taxonomy
    ).find((g) => g.familyKey === activeGrid.familyKey);
    setActiveGridId(sameFamily?.id ?? null);
  };

  const activePlates = useMemo<BundleSpecimen[]>(() => {
    if (activeGrid) return activeGrid.plates;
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
  }, [activeGrid, pool, layoutMeta.count, slotOffsets]);

  // Regenerate IG caption whenever active plates, filter, or style variant change
  useEffect(() => {
    if (isPostcard) return;
    setIgCaptionText(
      generateInstagramCaption(
        activePlates,
        filter,
        taxonomy,
        weatherDataset,
        igCaptionVariant
      )
    );
    setCopiedCaption(false);
  }, [isPostcard, activePlates, filter, taxonomy, weatherDataset, igCaptionVariant]);

  const handleCopyIgCaption = async () => {
    if (!igCaptionText.trim()) return;
    try {
      await navigator.clipboard.writeText(igCaptionText);
      setCopiedCaption(true);
      window.setTimeout(() => setCopiedCaption(false), 1800);
    } catch {
      // Fallback ignored
    }
  };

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
    if (activeGrid) return activeGrid.label;
    if (parts.length === 0) return `${pool.length} sightings in Amsterdam`;
    return `${parts.join(" · ")} · ${pool.length} sightings`;
  }, [filter, taxonomy, pool.length, activeGrid]);

  const handleCycleSlot = (slotIdx: number) => {
    if (activeGrid || pool.length <= layoutMeta.count) return;
    setSlotOffsets((prev) => ({
      ...prev,
      [slotIdx]: (prev[slotIdx] ?? 0) + 1,
    }));
  };

  const renderCardBlob = async (): Promise<{ blob: Blob; filename: string }> => {
    const W = exportSize.w;
    const H = exportSize.h;
    const k = W / 1080;
    const canvas = document.createElement("canvas");
    canvas.width = W;
    canvas.height = H;
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("Canvas unavailable");

    ctx.fillStyle = "#f4f3ef";
    ctx.fillRect(0, 0, W, H);

    const pad = Math.round((isPostcard ? 44 : isPrint ? 72 : 16) * k);
    const footerH = hasFooter && includeFooterOnPng ? Math.round(52 * k) : 0;
    const availW = W - pad * 2;
    const availH = H - pad * 2 - footerH;
    const cols = layoutMeta.cols;
    const gap = Math.round((cols === 1 ? 0 : cols === 2 ? 16 : cols === 3 ? 12 : 10) * k);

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

    const urls = activePlates.map((s) => {
      const cellPx = drawCellW;
      const src =
        cellPx > 1600 ? s.images.master : cellPx > 800 ? s.images.w1600 : s.images.w800;
      return mediaUrlFor(src, mediaBaseUrl);
    });
    const imgs = await Promise.all(urls.map(loadCanvasImage));

    for (let i = 0; i < imgs.length; i += 1) {
      const r = Math.floor(i / cols);
      const c = i % cols;
      const x = startX + c * (drawCellW + gap);
      const y = startY + r * (drawCellH + gap);
      drawCoverImage(ctx, imgs[i], x, y, drawCellW, drawCellH);
      ctx.strokeStyle = "rgba(17, 17, 17, 0.12)";
      ctx.lineWidth = Math.max(1, Math.round(k));
      ctx.strokeRect(x + 0.5, y + 0.5, drawCellW - 1, drawCellH - 1);
    }

    if (hasFooter && includeFooterOnPng) {
      ctx.fillStyle = "#5a5a5a";
      ctx.font = `500 ${Math.round(22 * k)}px ui-monospace, SFMono-Regular, Menlo, monospace`;
      ctx.textBaseline = "middle";
      const footerY = H - pad / 2 - footerH / 2 + Math.round(8 * k);
      ctx.textAlign = "left";
      ctx.fillText(caption.trim() || defaultAutoSubtitle, startX, footerY);
      ctx.textAlign = "right";
      ctx.fillText("dry.amsterdam  ·  @dry.ams", startX + drawTotalW, footerY);
    }

    const blob = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, "image/png")
    );
    if (!blob) throw new Error("Failed to encode PNG");
    const slug = activeGrid
      ? `${activeGrid.familyKey.replace(/[^a-z0-9]+/gi, "-")}-${activeGrid.rank}`
      : filter.bagOrigin || filter.bagColor || "amsterdam";
    return { blob, filename: `dry-${slug}-${layout}-${W}x${H}.png` };
  };

  const handleDownloadIgPng = async () => {
    if (activePlates.length === 0 || isExporting) return;
    setIsExporting(true);
    setExportStatus(`Rendering ${exportSize.w}×${exportSize.h} PNG...`);
    try {
      const { blob, filename } = await renderCardBlob();
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = filename;
      a.click();
      URL.revokeObjectURL(url);
      setExportStatus(`Downloaded ${exportSize.w}×${exportSize.h} PNG.`);
    } catch (err) {
      setExportStatus(
        err instanceof Error ? err.message : "Could not render PNG."
      );
    } finally {
      setIsExporting(false);
    }
  };

  const handleSendToMurmur = async () => {
    if (activePlates.length === 0 || isSendingToMurmur) return;
    setIsSendingToMurmur(true);
    setExportStatus("Rendering & sending to Murmur...");
    try {
      const { blob, filename } = await renderCardBlob();
      const dataUrl = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result || ""));
        reader.onerror = () => reject(new Error("Could not read PNG bytes."));
        reader.readAsDataURL(blob);
      });
      const resp = await fetch("/api/book/murmur", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          filename,
          contentType: "image/png",
          dataBase64: dataUrl,
          aspect: "4:5",
          caption: igCaptionText.trim() || defaultAutoSubtitle,
        }),
      });
      const json = (await resp.json().catch(() => null)) as {
        ok?: boolean;
        error?: string;
        postId?: string;
      } | null;
      if (!resp.ok || !json?.ok) {
        throw new Error(json?.error || `Murmur returned HTTP ${resp.status}`);
      }
      setExportStatus("Queued in Murmur (Dry Amsterdam · @dry.ams).");
    } catch (err) {
      setExportStatus(
        err instanceof Error ? err.message : "Could not send to Murmur."
      );
    } finally {
      setIsSendingToMurmur(false);
    }
  };

  if (isLoading && specimens.length === 0) {
    return (
      <p className="text-sm text-[var(--ink-muted)]">Loading live archive...</p>
    );
  }

  return (
    <div className="space-y-6">
      {/* 1-click Postcard / IG Post themes */}
      <div className="no-print flex flex-wrap items-center gap-1.5">
        <span className="meta-label mr-1">Theme</span>
        {STUDIO_THEMES.map((theme) => {
          const isActive = activeThemeId === theme.id;
          return (
            <button
              key={theme.id}
              type="button"
              onClick={() => applyTheme(theme)}
              className={`rounded-sm border px-2.5 py-1 text-xs font-medium transition-colors ${
                isActive
                  ? "border-[var(--ink-primary)] bg-[var(--ink-primary)] text-[var(--bg-surface)]"
                  : "border-[var(--line-hairline)] bg-[var(--bg-surface)] text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
              }`}
            >
              {theme.label}
            </button>
          );
        })}
      </div>

      <StudioFilterBar
        taxonomy={taxonomy}
        specimens={specimens}
        matchedCount={pool.length}
        filter={filter}
        onChange={(next) => {
          setActiveThemeId(null);
          setActiveGridId(null);
          setFilter(next);
        }}
      />

      {/* Strict grids: same facing, bag and bike in every cell */}
      {layoutMeta.count > 1 && (
        <div className="no-print flex flex-wrap items-end gap-3">
          <div className="min-w-[18rem] flex-1 sm:max-w-md">
            <IndexSelect
              label={`Grids ${layoutMeta.label}`}
              value={activeGridId ?? ""}
              onChange={(id) => applyGrid(grids.find((g) => g.id === id) ?? null)}
              emptyLabel="Free pick"
              options={grids.map((g) => ({
                value: g.id,
                label: `${g.label} · ${g.rank}/${g.familyGrids}`,
              }))}
            />
          </div>
          <button
            type="button"
            className="text-action"
            disabled={grids.length === 0}
            onClick={() => stepGrid(-1)}
          >
            Previous
          </button>
          <button
            type="button"
            className="text-action"
            disabled={grids.length === 0}
            onClick={() => stepGrid(1)}
          >
            Next
          </button>
          <span className="mono-meta text-xs text-[var(--ink-muted)]">
            {grids.length} grids from {gridFamilyCount} families
          </span>
        </div>
      )}

      {/* Layout + export controls */}
      <div className="no-print flex flex-wrap items-center justify-between gap-3 border-b border-[var(--line-hairline)] pb-3">
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="meta-label mr-1">Size</span>
          {LAYOUTS.map((l) => (
            <button
              key={l.id}
              type="button"
              className="choice"
              data-active={layout === l.id ? "true" : "false"}
              onClick={() => changeLayout(l.id)}
            >
              {l.label}
            </button>
          ))}
          {hasFooter && (
            <button
              type="button"
              className="toggle ml-2"
              aria-pressed={includeFooterOnPng}
              onClick={() => setIncludeFooterOnPng((v) => !v)}
            >
              Footer on front
            </button>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {hasFooter ? (
            <>
              {isPostcard && (
                <button
                  type="button"
                  className="action"
                  disabled={activePlates.length === 0}
                  onClick={() => window.print()}
                >
                  Print A6 Postcard PDF
                </button>
              )}
              <button
                type="button"
                className={isPrint ? "action" : "choice"}
                disabled={isExporting || activePlates.length === 0}
                onClick={handleDownloadIgPng}
              >
                {isExporting
                  ? "Rendering..."
                  : isPrint
                    ? "Download 300 dpi PNG"
                    : "Download Front PNG"}
              </button>
            </>
          ) : (
            <>
              <button
                type="button"
                className="action"
                disabled={isSendingToMurmur || activePlates.length === 0}
                onClick={handleSendToMurmur}
              >
                {isSendingToMurmur ? "Sending..." : "Send to Murmur"}
              </button>
              <button
                type="button"
                className="choice"
                disabled={isExporting || activePlates.length === 0}
                onClick={handleDownloadIgPng}
              >
                {isExporting ? "Rendering..." : "Download 1080×1350 PNG"}
              </button>
            </>
          )}
        </div>
      </div>

      {/* Editable caption line (postcard and print) */}
      {hasFooter ? (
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
      ) : exportStatus ? (
        <p className="no-print mono-meta text-xs text-[var(--ink-muted)]">
          {exportStatus}
        </p>
      ) : null}

      {/* Live front (+ A6 postcard back in postcard mode) */}
      <div className={isPostcard ? "grid gap-6 lg:grid-cols-2" : "mx-auto max-w-xl"}>
        {/* FRONT (4:5 / A6 portrait) */}
        <div className="space-y-2">
          <p className="no-print meta-label">
            {isPostcard
              ? "Front"
              : isPrint
                ? "40×50 cm print"
                : "1080×1350 IG grid"}
            {activeGrid ? "" : " (click any plate to swap)"}
          </p>
          <div
            className={`postcard-print-page flex aspect-[4/5] w-full flex-col justify-between border border-[var(--line-hairline)] bg-[#f4f3ef] text-[#111111] ${
              isPostcard ? "p-4 sm:p-6" : isPrint ? "p-6 sm:p-8" : "p-2"
            }`}
          >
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
            {hasFooter && includeFooterOnPng && (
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

      {/* Generative IG Caption box (IG Posts mode only) */}
      {!isPostcard && activePlates.length > 0 && (
        <div className="no-print mx-auto max-w-xl space-y-2 border border-[var(--line-hairline)] bg-[var(--bg-paper)] p-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="meta-label">Generated IG caption</span>
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                className="rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-2.5 py-1 text-xs font-medium text-[var(--ink-primary)] hover:bg-[var(--bg-paper)]"
                onClick={() => setIgCaptionVariant((v) => v + 1)}
              >
                Next style
              </button>
              <button
                type="button"
                className="action"
                onClick={handleCopyIgCaption}
              >
                {copiedCaption ? "Copied" : "Copy caption"}
              </button>
            </div>
          </div>
          <textarea
            value={igCaptionText}
            onChange={(e) => setIgCaptionText(e.target.value)}
            rows={4}
            aria-label="Generated Instagram caption"
            className="w-full resize-none border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-2.5 font-mono text-xs leading-relaxed text-[var(--ink-primary)] focus:outline-none"
          />
        </div>
      )}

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
