"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { StudioFilterBar } from "@/components/StudioFilterBar";
import { PrintPoster } from "@/components/PrintPoster";
import { StudioWallPreview } from "@/components/StudioWallPreview";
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
import { drawQr, qrModules, qrSvgPath } from "@/lib/qr";
import { type LabFile, fetchLabFiles, formatMegabytes, uploadLabFile } from "@/lib/lab-files";
import { tagPng } from "@/lib/png-meta";
import {
  type IssuedGrid,
  type StudioGrid,
  type StudioGridSize,
  buildPrintableGrids,
  buildStudioGrids,
  captionWithGrid,
  cleanSourceTag,
  fetchIssuedGrids,
  formatGridNumber,
  gridPlateKey,
  issueStudioGrid,
  PRINT_SIZES,
  printLayout,
  printMetaFor,
  printCount,
  printPixels,
  testPrintMeta,
  shortGridUrl,
  taggedUrl,
} from "@/lib/studio-grids";
import { StudioListing } from "@/components/StudioListing";
import { StudioReleases } from "@/components/StudioReleases";
import { drawPrintFooter } from "@/lib/print-sheet";
import printPrices from "@/lib/print-prices.json";
import { type WeatherDataset, loadWeatherData } from "@/lib/weather";

type CardGridLayout = "1x1" | "2x2" | "3x3" | "4x4";

const LAYOUTS: Array<{ id: CardGridLayout; label: string; cols: number; count: number }> = [
  { id: "1x1", label: "1×1", cols: 1, count: 1 },
  { id: "2x2", label: "2×2", cols: 2, count: 4 },
  { id: "3x3", label: "3×3", cols: 3, count: 9 },
  { id: "4x4", label: "4×4", cols: 4, count: 16 },
];

function layoutLabelFor(size: number): string {
  const side = Math.round(Math.sqrt(size));
  return `${side}×${side}`;
}

function identityLineFor(issued: IssuedGrid): string {
  return `${formatGridNumber(issued.number)} · ${layoutLabelFor(issued.size)} · ${issued.issuedAt}`;
}

interface StudioCardsClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  mode?: "postcard" | "post" | "print";
}

/** Export canvas per mode. Grid prints take their size from PRINT_SIZES. */
const EXPORT_SIZE = {
  postcard: { w: 1080, h: 1350 },
  post: { w: 1080, h: 1350 },
  print: { w: 4724, h: 5906 },
} as const;

const SITE_URL = "https://dry.amsterdam";
/** WhatsApp drops a link preview over about 300 KB. */
const SHARE_IMAGE_MAX_BYTES = 290_000;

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
  const [issuedGrids, setIssuedGrids] = useState<IssuedGrid[]>([]);
  const [labFiles, setLabFiles] = useState<LabFile[]>([]);
  const [copiedLabUrl, setCopiedLabUrl] = useState<string | null>(null);
  const [slotOffsets, setSlotOffsets] = useState<Record<number, number>>({});
  const [caption, setCaption] = useState("Vol. I (2024-2026)");
  // Waitlist source on the postcard QR, e.g. card-athenaeum for one stack.
  const [qrSource, setQrSource] = useState("card");
  const [igCaptionVariant, setIgCaptionVariant] = useState(0);
  const [igCaptionText, setIgCaptionText] = useState("");
  const [copiedCaption, setCopiedCaption] = useState(false);
  // Released print whose marketplace ad is open.
  const [listingId, setListingId] = useState<string | null>(null);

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
  const exportSize =
    isPrint && layout !== "1x1"
      ? printPixels(LAYOUTS.find((l) => l.id === layout)!.count as StudioGridSize)
      : EXPORT_SIZE[mode];
  const [isExporting, setIsExporting] = useState(false);
  const [isSendingToMurmur, setIsSendingToMurmur] = useState(false);
  const [exportStatus, setExportStatus] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    loadWeatherData().then((d) => {
      if (active) setWeatherDataset(d);
    });
    fetchIssuedGrids()
      .then((g) => {
        if (active) setIssuedGrids(g);
      })
      .catch(() => {
        // Studio still works without issued numbers.
      });
    if (isPrint) {
      fetchLabFiles()
        .then((files) => {
          if (active) setLabFiles(files);
        })
        .catch(() => {
          // Lab links stay empty without a Studio session.
        });
    }
    return () => {
      active = false;
    };
  }, [isPrint]);

  const pool = useMemo(
    () => filterAndSortStudioSpecimens(specimens, filter, weatherDataset),
    [specimens, filter, weatherDataset]
  );

  // Reset manual slot swaps when filter or layout changes
  useEffect(() => {
    setSlotOffsets({});
  }, [filter, layout]);

  const layoutMeta = LAYOUTS.find((l) => l.id === layout) ?? LAYOUTS[2];

  // Prints follow the photo budget: Studio offers only grids whose plates are
  // in no print of this size yet. Posts and postcards may reuse any plate.
  const gridsFor = useCallback(
    (size: StudioGridSize) =>
      isPrint
        ? buildPrintableGrids(specimens, size, taxonomy, issuedGrids)
        : buildStudioGrids(specimens, size, taxonomy),
    [isPrint, specimens, taxonomy, issuedGrids]
  );
  const grids = useMemo<StudioGrid[]>(
    () => (layoutMeta.count > 1 ? gridsFor(layoutMeta.count as StudioGridSize) : []),
    [gridsFor, layoutMeta.count]
  );
  const printedAtSize =
    isPrint && layoutMeta.count > 1
      ? printCount(issuedGrids, layoutMeta.count as StudioGridSize)
      : 0;
  const activeGrid = grids.find((g) => g.id === activeGridId) ?? null;
  const activeIssued = useMemo<IssuedGrid | null>(() => {
    if (!activeGrid) return null;
    const key = gridPlateKey(activeGrid.plates.map((p) => p.id));
    return issuedGrids.find((g) => gridPlateKey(g.plateIds) === key) ?? null;
  }, [activeGrid, issuedGrids]);
  const qrTag = isPrint ? "print" : qrSource.replace(/-+$/, "") || "card";
  const qrUrl = taggedUrl(activeIssued?.url ?? SITE_URL, qrTag);
  const qr = useMemo(() => qrModules(qrUrl), [qrUrl]);
  const identityLine = activeIssued ? identityLineFor(activeIssued) : null;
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
    const sameFamily = gridsFor(nextMeta.count as StudioGridSize).find(
      (g) => g.familyKey === activeGrid.familyKey
    );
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
    const generated = generateInstagramCaption(
      activePlates,
      filter,
      taxonomy,
      weatherDataset,
      igCaptionVariant
    );
    setIgCaptionText(activeIssued ? captionWithGrid(generated, activeIssued) : generated);
    setCopiedCaption(false);
  }, [isPostcard, activePlates, filter, taxonomy, weatherDataset, igCaptionVariant, activeIssued]);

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

  const renderCardBlob = async ({
    w = exportSize.w,
    h = exportSize.h,
    footer = isPrint || (hasFooter && includeFooterOnPng),
    mime = "image/png",
    quality,
    issued = activeIssued,
    test = false,
    released,
  }: {
    w?: number;
    h?: number;
    footer?: boolean;
    mime?: "image/png" | "image/jpeg";
    quality?: number;
    issued?: IssuedGrid | null;
    /** Print only: a lab test that carries no number. */
    test?: boolean;
    /** A released print: its frozen photos, whatever the controls show. */
    released?: { size: StudioGridSize; plates: BundleSpecimen[] };
  } = {}): Promise<{ blob: Blob; filename: string }> => {
    const W = w;
    const H = h;
    const k = W / 1080;
    const canvas = document.createElement("canvas");
    canvas.width = W;
    canvas.height = H;
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("Canvas unavailable");

    const printGrid =
      released ??
      (isPrint && footer && activeGrid ? { size: activeGrid.size, plates: activePlates } : null);
    const plates = printGrid?.plates ?? activePlates;
    // Prints are photos on bare paper: no ink outside the photos and the code.
    ctx.fillStyle = printGrid ? "#ffffff" : "#f4f3ef";
    ctx.fillRect(0, 0, W, H);
    const pad = Math.round((isPostcard ? 44 : isPrint ? 72 : 16) * k);
    const footerH = footer ? Math.round((issued ? 72 : 52) * k) : 0;
    const availW = W - pad * 2;
    const availH = H - pad * 2 - footerH;
    const cols = printGrid ? Math.sqrt(printGrid.size) : layoutMeta.cols;
    const gap = Math.round((cols === 1 ? 0 : cols === 2 ? 16 : cols === 3 ? 12 : 10) * k);

    const cellW = Math.floor((availW - gap * (cols - 1)) / cols);
    const cellH = Math.floor(cellW * 1.25);
    const totalH = cellH * cols + gap * (cols - 1);
    const scale = totalH > availH ? availH / totalH : 1;
    const drawCellW = Math.floor(cellW * scale);
    const drawCellH = Math.floor(cellH * scale);
    const drawTotalW = drawCellW * cols + gap * (cols - 1);
    const drawTotalH = drawCellH * cols + gap * (cols - 1);
    let startX = Math.floor((W - drawTotalW) / 2);
    let startY = Math.floor(pad + (availH - drawTotalH) / 2);
    let cellDrawW = drawCellW;
    let cellDrawH = drawCellH;
    let cellGap = gap;
    let gridDrawW = drawTotalW;
    if (printGrid) {
      // Same geometry as the on-screen PrintPoster.
      const g = printLayout(cols);
      startX = Math.round(g.left * W);
      startY = Math.round(g.top * W);
      cellDrawW = Math.round(g.cellW * W);
      cellDrawH = Math.round(g.cellH * W);
      cellGap = Math.round(g.gap * W);
      gridDrawW = cellDrawW * cols + cellGap * (cols - 1);
    }

    const urls = plates.map((s) => {
      const cellPx = cellDrawW;
      const src =
        cellPx > 1600 ? s.images.master : cellPx > 800 ? s.images.w1600 : s.images.w800;
      return mediaUrlFor(src, mediaBaseUrl);
    });
    const imgs = await Promise.all(urls.map(loadCanvasImage));

    for (let i = 0; i < imgs.length; i += 1) {
      const r = Math.floor(i / cols);
      const c = i % cols;
      const x = startX + c * (cellDrawW + cellGap);
      const y = startY + r * (cellDrawH + cellGap);
      drawCoverImage(ctx, imgs[i], x, y, cellDrawW, cellDrawH);
      if (!printGrid) {
        ctx.strokeStyle = "rgba(17, 17, 17, 0.12)";
        ctx.lineWidth = Math.max(1, Math.round(k));
        ctx.strokeRect(x + 0.5, y + 0.5, cellDrawW - 1, cellDrawH - 1);
      }
    }

    if (printGrid) {
      const meta = test ? testPrintMeta(SITE_URL) : printMetaFor(issued);
      drawPrintFooter(ctx, meta, W, cols, startX, gridDrawW);
    } else if (footer) {
      ctx.fillStyle = "#5a5a5a";
      ctx.font = `500 ${Math.round(22 * k)}px ui-monospace, SFMono-Regular, Menlo, monospace`;
      ctx.textBaseline = "middle";
      const footerTop = startY + drawTotalH + Math.round(14 * k);
      const footerY = footerTop + footerH / 2 - Math.round(7 * k);
      const right = startX + drawTotalW;
      ctx.textAlign = "left";
      if (issued) {
        ctx.fillStyle = "#111111";
        ctx.fillText(identityLineFor(issued), startX, footerY - Math.round(14 * k));
        ctx.fillStyle = "#5a5a5a";
        ctx.fillText(caption.trim() || defaultAutoSubtitle, startX, footerY + Math.round(16 * k));
        const qrSize = footerH;
        drawQr(ctx, qrModules(taggedUrl(issued.url, qrTag)), right - qrSize, footerTop, qrSize);
        ctx.textAlign = "right";
        ctx.fillText(shortGridUrl(issued.url), right - qrSize - Math.round(14 * k), footerY);
      } else {
        ctx.fillText(caption.trim() || defaultAutoSubtitle, startX, footerY);
        ctx.textAlign = "right";
        ctx.fillText("dry.amsterdam  ·  @dry.ams", right, footerY);
      }
    }

    const encoded = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, mime, quality)
    );
    if (!encoded) throw new Error("Failed to encode image");
    // Print files carry their print resolution (300, 240 or 200 dpi) so the
    // lab reads the right physical size. Every PNG is tagged sRGB.
    const printDpi =
      printGrid && W === printPixels(printGrid.size).w ? PRINT_SIZES[printGrid.size].dpi : undefined;
    const blob = mime === "image/png" ? await tagPng(encoded, printDpi) : encoded;
    const slug = test
      ? "test"
      : issued
      ? `grid-${String(issued.number).padStart(3, "0")}`
      : activeGrid
        ? `${activeGrid.familyKey.replace(/[^a-z0-9]+/gi, "-")}-${activeGrid.rank}`
        : filter.bagOrigin || filter.bagColor || "amsterdam";
    const ext = mime === "image/jpeg" ? "jpg" : "png";
    return { blob, filename: `dry-${slug}-${cols}x${cols}-${W}x${H}.${ext}` };
  };

  const blobToDataUrl = (blob: Blob) =>
    new Promise<string>((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result || ""));
      reader.onerror = () => reject(new Error("Could not read image bytes."));
      reader.readAsDataURL(blob);
    });

  /**
   * Freezes the active strict grid on first export (adr/0009). Returns null
   * for a free pick, or when issuing fails; the export still runs.
   */
  const ensureIssued = async (): Promise<IssuedGrid | null> => {
    if (!activeGrid) return null;
    // A print export also marks the grid as a print, which spends its plates.
    if (activeIssued && (!isPrint || activeIssued.print)) return activeIssued;
    try {
      let shareImage = "";
      if (!activeIssued) {
        let share = await renderCardBlob({ w: 800, h: 1000, footer: false, mime: "image/jpeg", quality: 0.82, issued: null });
        if (share.blob.size > SHARE_IMAGE_MAX_BYTES) {
          share = await renderCardBlob({ w: 800, h: 1000, footer: false, mime: "image/jpeg", quality: 0.62, issued: null });
        }
        shareImage = await blobToDataUrl(share.blob);
      }
      const issued = await issueStudioGrid(activeGrid, shareImage, { print: isPrint });
      setIssuedGrids((prev) =>
        prev.some((g) => g.id === issued.id)
          ? prev.map((g) => (g.id === issued.id ? issued : g))
          : [...prev, issued]
      );
      return issued;
    } catch (err) {
      setExportStatus(
        `Not issued: ${err instanceof Error ? err.message : "unknown error"}. ${isPrint ? "Print not exported." : "Exporting without a number."}`
      );
      return null;
    }
  };

  const releasePrice =
    isPrint && activeGrid ? printPrices[String(activeGrid.size) as keyof typeof printPrices] : null;

  /** A release is permanent, so it always asks first. */
  const confirmRelease = () =>
    Boolean(activeIssued?.print) ||
    window.confirm(
      `Release for €${releasePrice}? The print gets a permanent number, goes on sale, and these photos go in no other print of this size. Check every photo first.`
    );

  const handleRelease = async () => {
    if (!activeGrid || isExporting || !confirmRelease()) return;
    setIsExporting(true);
    try {
      const issued = await ensureIssued();
      if (issued) {
        setActiveGridId(null);
        setExportStatus(`Released ${formatGridNumber(issued.number)}.`);
      }
    } catch (err) {
      setExportStatus(err instanceof Error ? err.message : "Could not release.");
    } finally {
      setIsExporting(false);
    }
  };

  /** Uploads a print file to R2 and returns its lab link. A failed upload keeps the download. */
  const shareWithLab = async (
    file: { blob: Blob; filename: string },
    meta: { kind: "test" | "print"; gridId?: string | null }
  ): Promise<LabFile | null> => {
    const total = formatMegabytes(file.blob.size);
    try {
      const uploaded = await uploadLabFile(file.blob, file.filename, meta, (sent, size) =>
        setExportStatus(`Uploading for the lab: ${formatMegabytes(sent)} of ${formatMegabytes(size)}...`)
      );
      setLabFiles((prev) => [...prev, uploaded]);
      return uploaded;
    } catch (err) {
      setExportStatus(
        `Downloaded, but the lab upload failed (${total}): ${err instanceof Error ? err.message : "unknown error"}.`
      );
      return null;
    }
  };

  const copyLabUrl = async (url: string) => {
    try {
      await navigator.clipboard.writeText(url);
      setCopiedLabUrl(url);
      window.setTimeout(() => setCopiedLabUrl(null), 1800);
    } catch {
      // The link stays visible to copy by hand.
    }
  };

  const saveFile = ({ blob, filename }: { blob: Blob; filename: string }) => {
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    a.click();
    URL.revokeObjectURL(url);
  };

  /** A full-size file for the lab. It issues, releases and spends nothing. */
  const handleTestFile = async () => {
    if (!activeGrid || isExporting) return;
    setIsExporting(true);
    setExportStatus(`Rendering ${exportSize.w}×${exportSize.h} test file...`);
    try {
      const file = await renderCardBlob({ footer: true, issued: null, test: true });
      saveFile(file);
      const uploaded = await shareWithLab(file, { kind: "test" });
      if (uploaded) setExportStatus("Test file downloaded and ready for the lab below. Nothing was released.");
    } catch (err) {
      setExportStatus(err instanceof Error ? err.message : "Could not render PNG.");
    } finally {
      setIsExporting(false);
    }
  };

  /** The full-size file of a released print, from its frozen photos. */
  const handleReleasedFile = async (issued: IssuedGrid) => {
    if (isExporting) return;
    const plates = issued.plateIds.flatMap((id) => specimens.find((s) => s.id === id) ?? []);
    const label = formatGridNumber(issued.number);
    if (plates.length !== issued.size) {
      setExportStatus(`${label}: a photo is no longer live, so there is no file.`);
      return;
    }
    setIsExporting(true);
    const { w, h } = printPixels(issued.size);
    setExportStatus(`${label}: rendering ${w}×${h}...`);
    try {
      const file = await renderCardBlob({ w, h, footer: true, issued, released: { size: issued.size, plates } });
      saveFile(file);
      const uploaded = await shareWithLab(file, { kind: "print", gridId: issued.id });
      if (uploaded) setExportStatus(`${label}: downloaded and ready for the lab.`);
    } catch (err) {
      setExportStatus(err instanceof Error ? err.message : "Could not render PNG.");
    } finally {
      setIsExporting(false);
    }
  };

  const handleDownloadIgPng = async () => {
    if (activePlates.length === 0 || isExporting) return;
    if (isPrint && !activeGrid) {
      setExportStatus("Pick a grid to print. A print is always one issued grid.");
      return;
    }
    if (isPrint && !confirmRelease()) return;
    setIsExporting(true);
    setExportStatus(`Rendering ${exportSize.w}×${exportSize.h} PNG...`);
    try {
      const issued = await ensureIssued();
      if (isPrint && !issued) return;
      const file = await renderCardBlob({ issued });
      saveFile(file);
      if (isPrint && issued) {
        const uploaded = await shareWithLab(file, { kind: "print", gridId: issued.id });
        // Its plates are spent at this size, so the picker moves on.
        setActiveGridId(null);
        if (uploaded) {
          setExportStatus(
            `Printed ${formatGridNumber(issued.number)}. The lab link is below. Its plates go in no other ${layoutLabelFor(issued.size)} print.`
          );
        }
      } else {
        setExportStatus(`Downloaded ${exportSize.w}×${exportSize.h} PNG.`);
      }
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
      const issued = await ensureIssued();
      const { blob, filename } = await renderCardBlob({ issued });
      const dataUrl = await blobToDataUrl(blob);
      const baseCaption = igCaptionText.trim() || defaultAutoSubtitle;
      const postCaption =
        issued && !baseCaption.includes(issued.url.replace(/^https?:\/\//, ""))
          ? captionWithGrid(baseCaption, issued)
          : baseCaption;
      const resp = await fetch("/api/book/murmur", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          filename,
          contentType: "image/png",
          dataBase64: dataUrl,
          aspect: "4:5",
          caption: postCaption,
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

  const listed = issuedGrids.find((g) => g.id === listingId && g.print && !g.sold) ?? null;
  const listedPlates = listed
    ? listed.plateIds.flatMap((id) => specimens.find((s) => s.id === id) ?? [])
    : [];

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

      {/* Strict grids: same facing, bag type and bike brand in every cell */}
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
            {isPrint
              ? `${grids.length} prints left at this size · ${printedAtSize} printed`
              : `${grids.length} grids from ${gridFamilyCount} families`}
          </span>
          {activeGrid && (
            <span className="mono-meta basis-full text-xs text-[var(--ink-muted)]">
              {activeIssued ? (
                <>
                  {identityLine} ·{" "}
                  <a
                    href={activeIssued.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="text-action"
                  >
                    {shortGridUrl(activeIssued.url)}
                  </a>
                </>
              ) : (
                "Not issued yet. The first export issues the next number."
              )}
            </span>
          )}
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
          {isPostcard && (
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
                  onClick={async () => {
                    await ensureIssued();
                    // Let React paint the number and QR before the print dialog.
                    window.setTimeout(() => window.print(), 120);
                  }}
                >
                  Print A6 Postcard PDF
                </button>
              )}
              {isPrint && activeGrid && (
                <button
                  type="button"
                  className="choice"
                  disabled={isExporting}
                  onClick={() => void handleTestFile()}
                >
                  Download test file
                </button>
              )}
              {releasePrice !== null && !activeIssued?.print && (
                <button
                  type="button"
                  className="action"
                  disabled={isExporting}
                  onClick={() => void handleRelease()}
                >
                  Release for €{releasePrice}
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
                    ? "Download print PNG"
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

      {/* Editable caption line (postcard only; prints carry metadata) */}
      {isPostcard ? (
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
          <label className="meta-label shrink-0" htmlFor="studio-card-source">
            QR source
          </label>
          <input
            id="studio-card-source"
            type="text"
            value={qrSource}
            onChange={(e) => setQrSource(cleanSourceTag(e.target.value))}
            placeholder="card"
            className="index-input max-w-[12rem] text-xs"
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

      {/* Lab links: anyone with a link can download that full-size file. */}
      {isPrint && labFiles.length > 0 && (
        <div className="no-print space-y-1.5 border-b border-[var(--line-hairline)] pb-3">
          <p className="meta-label">Lab links</p>
          <ul className="space-y-1">
            {[...labFiles]
              .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
              .slice(0, 8)
              .map((f) => {
                const grid = f.gridId ? issuedGrids.find((g) => g.id === f.gridId) : null;
                return (
                  <li
                    key={f.token}
                    className="mono-meta flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-[var(--ink-muted)]"
                  >
                    <span>
                      {grid ? formatGridNumber(grid.number) : f.kind === "test" ? "Test file" : "Print"} ·{" "}
                      {formatMegabytes(f.bytes)} · {f.createdAt.slice(0, 10)}
                    </span>
                    <a href={f.url} className="text-action break-all">
                      {f.url.replace(/^https?:\/\//, "")}
                    </a>
                    <button type="button" className="text-action" onClick={() => void copyLabUrl(f.url)}>
                      {copiedLabUrl === f.url ? "Copied" : "Copy link"}
                    </button>
                  </li>
                );
              })}
          </ul>
        </div>
      )}

      {/* Live front (+ A6 postcard back in postcard mode) */}
      <div className={isPostcard ? "grid gap-6 lg:grid-cols-2" : "mx-auto max-w-xl"}>
        {/* FRONT (4:5 / A6 portrait) */}
        <div className="space-y-2">
          <p className="no-print meta-label">
            {isPostcard
              ? "Front"
              : isPrint
                ? layoutMeta.count > 1
                  ? `${PRINT_SIZES[layoutMeta.count as StudioGridSize].wCm}×${PRINT_SIZES[layoutMeta.count as StudioGridSize].hCm} cm print`
                  : "Print"
                : "1080×1350 IG grid"}
            {activeGrid ? "" : " (click any plate to swap)"}
          </p>
          {isPrint && activeGrid ? (
            <PrintPoster
              plates={activeGrid.plates}
              cols={layoutMeta.cols}
              meta={printMetaFor(activeIssued)}
              mediaBaseUrl={mediaBaseUrl}
            />
          ) : (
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
                <span className="truncate">
                  {identityLine ? `${identityLine} · ` : ""}
                  {caption || defaultAutoSubtitle}
                </span>
                <span className="shrink-0">
                  {activeIssued ? shortGridUrl(activeIssued.url) : "dry.amsterdam · @dry.ams"}
                </span>
              </div>
            )}
          </div>
          )}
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
                  {identityLine && (
                    <p className="mono-meta text-[9px] text-[#111111]">{identityLine}</p>
                  )}
                  <p className="mono-meta text-[9px] text-[#5a5a5a]">
                    {caption || defaultAutoSubtitle}
                  </p>
                </div>
                <div className="flex items-end gap-2.5">
                  <svg
                    xmlns="http://www.w3.org/2000/svg"
                    viewBox={`0 0 ${qr.length + 2} ${qr.length + 2}`}
                    shapeRendering="crispEdges"
                    className="h-11 w-11 shrink-0 border border-black/15 bg-white"
                    role="img"
                    aria-label={`QR code for ${qrUrl}`}
                  >
                    <path fill="#ffffff" d={`M0 0h${qr.length + 2}v${qr.length + 2}H0z`} />
                    <path fill="#111111" d={qrSvgPath(qr)} />
                  </svg>
                  <div className="mono-meta space-y-0.5 text-[8px] leading-snug text-[#5a5a5a]">
                    <p>Electric bikes in Amsterdam with plastic bags over their saddles.</p>
                    <p className="pt-0.5 text-[#111111]">
                      {activeIssued ? shortGridUrl(activeIssued.url) : "dry.amsterdam · @dry.ams"}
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

      {isPrint && (
        <div className="no-print">
          <StudioWallPreview
            specimens={specimens}
            taxonomy={taxonomy}
            mediaBaseUrl={mediaBaseUrl}
            familyKey={activeGrid?.familyKey ?? null}
            issuedGrids={issuedGrids}
          />
        </div>
      )}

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

      {isPrint && activeGrid && (
        <StudioListing
          key={activeGrid.id}
          size={activeGrid.size}
          rule={activeGrid.filter}
          plates={activeGrid.plates}
          issued={activeIssued?.print ? activeIssued : null}
          taxonomy={taxonomy}
          mediaBaseUrl={mediaBaseUrl}
        />
      )}

      {isPrint && (
        <StudioReleases
          grids={issuedGrids}
          status={exportStatus}
          busy={isExporting}
          onFile={(grid) => void handleReleasedFile(grid)}
          openId={listingId}
          onListing={(id) => setListingId((prev) => (prev === id ? null : id))}
          onChange={(next) => setIssuedGrids((prev) => prev.map((g) => (g.id === next.id ? next : g)))}
        />
      )}

      {isPrint && listed && (
        <StudioListing
          key={listed.id}
          size={listed.size}
          rule={listed.rule}
          plates={listedPlates}
          issued={listed}
          taxonomy={taxonomy}
          mediaBaseUrl={mediaBaseUrl}
        />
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
