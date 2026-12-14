"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { StudioFilterBar } from "@/components/StudioFilterBar";
import { labelFor, mediaUrlFor } from "@/lib/format";
import type { TaxonomyCatalog } from "@/lib/schema";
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
  type WeatherDataset,
  computeWeatherSummary,
  loadWeatherData,
} from "@/lib/weather";

interface StudioPostsClientProps {
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
}

const PLATE_COUNT_OPTIONS = [12, 20, 30, 40];
const PACE_OPTIONS = [
  { ms: 180, label: "0.18s (fast)" },
  { ms: 250, label: "0.25s (snappy)" },
  { ms: 350, label: "0.35s (steady)" },
  { ms: 500, label: "0.50s (calm)" },
];

export function StudioPostsClient({
  taxonomy,
  mediaBaseUrl,
}: StudioPostsClientProps) {
  const { bundle, isLoading } = useLiveArchive();
  const specimens = bundle.specimens;

  const [weatherDataset, setWeatherDataset] = useState<WeatherDataset | null>(null);
  const [filter, setFilter] = useState<StudioFilterState>(DEFAULT_STUDIO_FILTER);
  const [activeThemeId, setActiveThemeId] = useState<string | null>(null);
  const [plateCount, setPlateCount] = useState(24);
  const [paceMs, setPaceMs] = useState(250);
  const [includeFinaleGrid, setIncludeFinaleGrid] = useState(true);
  const [headline, setHeadline] = useState("592 e-bikes in Amsterdam.");
  const [subline, setSubline] = useState("43% were photographed on dry days.");
  const [footer, setFooter] = useState("dry.amsterdam · @dry.ams");

  const [isPlaying, setIsPlaying] = useState(true);
  const [previewFrame, setPreviewFrame] = useState(0);
  const [isRendering, setIsRendering] = useState(false);
  const [renderProgress, setRenderProgress] = useState<string | null>(null);
  const [renderedVideoUrl, setRenderedVideoUrl] = useState<string | null>(null);
  const [renderedBlob, setRenderedBlob] = useState<Blob | null>(null);
  const [renderedFileName, setRenderedFileName] = useState<string>("dry-reel.mp4");
  const [isSendingToMurmur, setIsSendingToMurmur] = useState(false);
  const [igCaptionVariant, setIgCaptionVariant] = useState(0);
  const [igCaptionText, setIgCaptionText] = useState("");
  const [copiedCaption, setCopiedCaption] = useState(false);
  const timerRef = useRef<number | null>(null);

  useEffect(() => {
    return () => {
      if (renderedVideoUrl) URL.revokeObjectURL(renderedVideoUrl);
    };
  }, [renderedVideoUrl]);

  useEffect(() => {
    let active = true;
    loadWeatherData().then((d) => {
      if (active) setWeatherDataset(d);
    });
    return () => {
      active = false;
    };
  }, []);

  // Update default headline/subline once live archive & weather load
  useEffect(() => {
    if (specimens.length === 0) return;
    setHeadline(`${specimens.length} e-bikes in Amsterdam.`);
    if (weatherDataset) {
      const summary = computeWeatherSummary(specimens, weatherDataset);
      if (summary && summary.matchedCount > 0) {
        setSubline(`${summary.dryPct}% were photographed on dry days.`);
      }
    }
  }, [specimens.length, weatherDataset]);

  const pool = useMemo(
    () => filterAndSortStudioSpecimens(specimens, filter, weatherDataset),
    [specimens, filter, weatherDataset]
  );

  const sequence = useMemo(
    () => pool.slice(0, Math.min(plateCount, pool.length)),
    [pool, plateCount]
  );

  useEffect(() => {
    setIgCaptionText(
      generateInstagramCaption(
        sequence,
        filter,
        taxonomy,
        weatherDataset,
        igCaptionVariant
      )
    );
    setCopiedCaption(false);
  }, [sequence, filter, taxonomy, weatherDataset, igCaptionVariant]);

  const handleCopyIgCaption = async () => {
    if (!igCaptionText.trim()) return;
    try {
      await navigator.clipboard.writeText(igCaptionText);
      setCopiedCaption(true);
      window.setTimeout(() => setCopiedCaption(false), 1800);
    } catch {
      // Ignore clipboard failure
    }
  };

  const totalPreviewSteps =
    sequence.length + (includeFinaleGrid && sequence.length >= 9 ? 1 : 0) + 1;

  // Interactive preview loop
  useEffect(() => {
    if (!isPlaying || sequence.length === 0) return;
    const isEndStep = previewFrame >= sequence.length;
    const delay = isEndStep ? 1600 : paceMs;
    timerRef.current = window.setTimeout(() => {
      setPreviewFrame((prev) => (prev + 1) % totalPreviewSteps);
    }, delay);
    return () => {
      if (timerRef.current != null) window.clearTimeout(timerRef.current);
    };
  }, [isPlaying, previewFrame, paceMs, sequence.length, totalPreviewSteps]);

  const totalDurationSec = useMemo(() => {
    const cuts = (sequence.length * paceMs) / 1000;
    const finale = includeFinaleGrid && sequence.length >= 9 ? 1.8 : 0;
    const endCard = 2.2;
    return (cuts + finale + endCard).toFixed(1);
  }, [sequence.length, paceMs, includeFinaleGrid]);

  const activeCategoryLabel = useMemo(() => {
    if (filter.bagOrigin && filter.bagOrigin !== "__unlabeled__") {
      return labelFor(filter.bagOrigin, taxonomy.bagOrigin);
    }
    if (filter.bagColor) return labelFor(filter.bagColor, taxonomy.bagColor);
    if (filter.weather === "dry") return "Dry days";
    if (filter.timeOfDay) return filter.timeOfDay;
    return "Dry Amsterdam";
  }, [filter, taxonomy]);

  const handleRenderReel = async () => {
    if (sequence.length === 0 || isRendering) return;
    setIsPlaying(false);
    setIsRendering(true);
    setRenderProgress(`Loading ${sequence.length} plates...`);

    try {
      const W = 1080;
      const H = 1920;
      const canvas = document.createElement("canvas");
      canvas.width = W;
      canvas.height = H;
      const ctx = canvas.getContext("2d");
      if (!ctx) throw new Error("Canvas 2D context unavailable.");

      const urls = sequence.map((s) => mediaUrlFor(s.images.w800, mediaBaseUrl));
      const imgs = await Promise.all(urls.map(loadCanvasImage));

      const candidates = [
        "video/mp4;codecs=avc1.42E01E",
        "video/mp4",
        "video/webm;codecs=vp9",
        "video/webm;codecs=vp8",
        "video/webm",
      ];
      const mimeType =
        candidates.find((m) => MediaRecorder.isTypeSupported(m)) || "";
      const stream = canvas.captureStream(30);
      const recorder = mimeType
        ? new MediaRecorder(stream, { mimeType, videoBitsPerSecond: 8_000_000 })
        : new MediaRecorder(stream);

      const chunks: BlobPart[] = [];
      recorder.ondataavailable = (ev) => {
        if (ev.data && ev.data.size > 0) chunks.push(ev.data);
      };

      const donePromise = new Promise<Blob>((resolve) => {
        recorder.onstop = () => {
          resolve(
            new Blob(chunks, { type: recorder.mimeType || "video/webm" })
          );
        };
      });

      const sleep = (ms: number) =>
        new Promise<void>((r) => window.setTimeout(r, ms));

      const drawFrameChrome = (label: string, counter: string) => {
        ctx.fillStyle = "#5a5a5a";
        ctx.font = "500 26px ui-monospace, SFMono-Regular, Menlo, monospace";
        ctx.textBaseline = "middle";
        ctx.textAlign = "left";
        ctx.fillText(label.toUpperCase(), 72, 178);
        ctx.textAlign = "right";
        ctx.fillText(counter, W - 72, 178);

        ctx.textAlign = "center";
        ctx.fillText(footer, W / 2, H - 150);
      };

      recorder.start(100);

      // 1. Rapid-cut 4:5 plates centered in 9:16 Swiss paper frame
      const plateW = W - 144; // 936 px
      const plateH = Math.round(plateW * 1.25); // 1170 px
      const plateX = Math.floor((W - plateW) / 2);
      const plateY = Math.floor((H - plateH) / 2);

      for (let i = 0; i < imgs.length; i += 1) {
        setRenderProgress(`Recording frame ${i + 1} / ${imgs.length}...`);
        ctx.fillStyle = "#f4f3ef";
        ctx.fillRect(0, 0, W, H);
        drawCoverImage(ctx, imgs[i], plateX, plateY, plateW, plateH);
        ctx.strokeStyle = "rgba(17, 17, 17, 0.14)";
        ctx.lineWidth = 2;
        ctx.strokeRect(plateX, plateY, plateW, plateH);
        drawFrameChrome(
          activeCategoryLabel,
          `${String(i + 1).padStart(2, "0")} / ${String(imgs.length).padStart(2, "0")}`
        );
        await sleep(paceMs);
      }

      // 2. Optional 3x3 finale wall
      if (includeFinaleGrid && imgs.length >= 9) {
        setRenderProgress("Recording 3×3 finale wall...");
        ctx.fillStyle = "#f4f3ef";
        ctx.fillRect(0, 0, W, H);
        const gap = 14;
        const cellW = Math.floor((plateW - gap * 2) / 3);
        const cellH = Math.floor(cellW * 1.25);
        const gridW = cellW * 3 + gap * 2;
        const gridH = cellH * 3 + gap * 2;
        const gx0 = Math.floor((W - gridW) / 2);
        const gy0 = Math.floor((H - gridH) / 2);
        for (let i = 0; i < 9; i += 1) {
          const r = Math.floor(i / 3);
          const c = i % 3;
          drawCoverImage(
            ctx,
            imgs[i],
            gx0 + c * (cellW + gap),
            gy0 + r * (cellH + gap),
            cellW,
            cellH
          );
        }
        drawFrameChrome(activeCategoryLabel, "3×3");
        await sleep(1800);
      }

      // 3. Clean Swiss typographic end-card
      setRenderProgress("Recording end card...");
      ctx.fillStyle = "#111111";
      ctx.fillRect(0, 0, W, H);
      ctx.fillStyle = "#f4f3ef";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.font = "600 54px Inter, -apple-system, BlinkMacSystemFont, sans-serif";
      ctx.fillText(headline, W / 2, H / 2 - 44, W - 140);
      ctx.fillStyle = "#b5b3ac";
      ctx.font = "400 36px Inter, -apple-system, BlinkMacSystemFont, sans-serif";
      ctx.fillText(subline, W / 2, H / 2 + 28, W - 140);
      ctx.fillStyle = "#8a8880";
      ctx.font = "500 26px ui-monospace, SFMono-Regular, Menlo, monospace";
      ctx.fillText(footer, W / 2, H / 2 + 130);
      await sleep(2200);

      recorder.stop();
      const blob = await donePromise;
      const ext = blob.type.includes("mp4") ? "mp4" : "webm";
      if (renderedVideoUrl) URL.revokeObjectURL(renderedVideoUrl);
      const url = URL.createObjectURL(blob);
      const slug = filter.bagOrigin || filter.bagColor || "amsterdam";
      const fileName = `dry-reel-${slug}-${sequence.length}plates.${ext}`;
      setRenderedVideoUrl(url);
      setRenderedBlob(blob);
      setRenderedFileName(fileName);
      setRenderProgress(`Ready: ${ext.toUpperCase()} (${totalDurationSec}s).`);
    } catch (err) {
      setRenderProgress(
        err instanceof Error ? err.message : "Could not render Reel."
      );
    } finally {
      setIsRendering(false);
    }
  };

  const handleSendReelToMurmur = async () => {
    if (!renderedBlob || isSendingToMurmur) return;
    setIsSendingToMurmur(true);
    setRenderProgress("Uploading Reel to Murmur...");
    try {
      const dataUrl = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result || ""));
        reader.onerror = () => reject(new Error("Could not read video bytes."));
        reader.readAsDataURL(renderedBlob);
      });
      const resp = await fetch("/api/book/murmur", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          filename: renderedFileName,
          contentType: renderedBlob.type || "video/mp4",
          dataBase64: dataUrl,
          aspect: "9:16",
          caption: igCaptionText.trim() || `${headline} ${subline}`,
        }),
      });
      const json = (await resp.json().catch(() => null)) as {
        ok?: boolean;
        error?: string;
      } | null;
      if (!resp.ok || !json?.ok) {
        throw new Error(json?.error || `Murmur returned HTTP ${resp.status}`);
      }
      setRenderProgress("Queued Reel in Murmur (Dry Amsterdam · @dry.ams).");
    } catch (err) {
      setRenderProgress(
        err instanceof Error ? err.message : "Could not send Reel to Murmur."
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

  const showingFinale =
    includeFinaleGrid &&
    sequence.length >= 9 &&
    previewFrame === sequence.length;
  const showingEndCard = previewFrame >= totalPreviewSteps - 1;
  const currentPlate =
    !showingFinale && !showingEndCard ? sequence[previewFrame] ?? sequence[0] : null;

  const applyTheme = (theme: StudioThemePreset) => {
    setActiveThemeId(theme.id);
    setHeadline(theme.reelHeadline);
    setSubline(theme.reelSubline);
    setRenderedVideoUrl(null);
    setPreviewFrame(0);
    setIsPlaying(true);
    setFilter((prev) => ({
      ...DEFAULT_STUDIO_FILTER,
      highResOnly: prev.highResOnly,
      ...theme.filter,
    }));
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center gap-1.5">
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
          setFilter(next);
        }}
      />

      <div className="grid gap-8 lg:grid-cols-[1fr_320px]">
        {/* Controls */}
        <div className="space-y-5">
          <div className="space-y-2">
            <p className="meta-label">Plates in Reel</p>
            <div className="flex flex-wrap gap-1.5">
              {PLATE_COUNT_OPTIONS.map((n) => (
                <button
                  key={n}
                  type="button"
                  className="choice"
                  data-active={plateCount === n ? "true" : "false"}
                  onClick={() => setPlateCount(n)}
                >
                  {n} plates
                </button>
              ))}
            </div>
          </div>

          <div className="space-y-2">
            <p className="meta-label">Cut pace</p>
            <div className="flex flex-wrap gap-1.5">
              {PACE_OPTIONS.map((p) => (
                <button
                  key={p.ms}
                  type="button"
                  className="choice"
                  data-active={paceMs === p.ms ? "true" : "false"}
                  onClick={() => setPaceMs(p.ms)}
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              className="toggle"
              aria-pressed={includeFinaleGrid}
              onClick={() => setIncludeFinaleGrid((v) => !v)}
            >
              Include 3×3 finale wall
            </button>
            <span className="mono-meta text-xs text-[var(--ink-muted)]">
              Total length: ~{totalDurationSec}s (9:16 · 1080×1920)
            </span>
          </div>

          <div className="space-y-3 border-t border-[var(--line-hairline)] pt-4">
            <p className="meta-label">End card copy</p>
            <div className="space-y-2">
              <input
                type="text"
                value={headline}
                onChange={(e) => setHeadline(e.target.value)}
                aria-label="End card headline"
                className="index-input text-sm font-medium"
              />
              <input
                type="text"
                value={subline}
                onChange={(e) => setSubline(e.target.value)}
                aria-label="End card subline"
                className="index-input text-xs"
              />
              <input
                type="text"
                value={footer}
                onChange={(e) => setFooter(e.target.value)}
                aria-label="End card footer"
                className="index-input mono-meta text-xs"
              />
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2 pt-2">
            <button
              type="button"
              className="action"
              disabled={isRendering || sequence.length === 0}
              onClick={handleRenderReel}
            >
              {isRendering ? "Rendering Reel..." : "Render 9:16 Reel"}
            </button>
            {renderedVideoUrl && (
              <>
                <button
                  type="button"
                  className="action"
                  disabled={isSendingToMurmur}
                  onClick={handleSendReelToMurmur}
                >
                  {isSendingToMurmur ? "Sending..." : "Send to Murmur"}
                </button>
                <a
                  href={renderedVideoUrl}
                  download={renderedFileName}
                  className="choice"
                >
                  Download video
                </a>
              </>
            )}
            <button
              type="button"
              className="choice"
              disabled={isRendering || sequence.length === 0}
              onClick={() => {
                setRenderedVideoUrl(null);
                setIsPlaying((v) => !v);
              }}
            >
              {isPlaying ? "Pause preview" : "Play preview"}
            </button>
          </div>

          {renderProgress && (
            <p className="mono-meta text-xs text-[var(--ink-muted)]">
              {renderProgress}
            </p>
          )}

          {sequence.length > 0 && (
            <div className="space-y-2 border-t border-[var(--line-hairline)] pt-4">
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
                    className="choice"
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
                aria-label="Generated Instagram Reel caption"
                className="w-full resize-none border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-2.5 font-mono text-xs leading-relaxed text-[var(--ink-primary)] focus:outline-none"
              />
            </div>
          )}
        </div>

        {/* Live 9:16 vertical Reel player */}
        <div className="space-y-2">
          <div className="flex items-baseline justify-between">
            <p className="meta-label">
              {renderedVideoUrl ? "Rendered video player" : "Live 9:16 player"}
            </p>
            {renderedVideoUrl && (
              <button
                type="button"
                className="text-action text-[11px]"
                onClick={() => {
                  setRenderedVideoUrl(null);
                  setIsPlaying(true);
                }}
              >
                Back to live preview
              </button>
            )}
          </div>
          {renderedVideoUrl ? (
            <video
              src={renderedVideoUrl}
              controls
              autoPlay
              loop
              playsInline
              className="aspect-[9/16] w-full border border-[var(--line-hairline)] bg-black object-contain"
            />
          ) : (
            <div className="space-y-2">
              <div className="relative flex aspect-[9/16] w-full flex-col justify-between overflow-hidden border border-[var(--line-hairline)] bg-[#f4f3ef] p-5 text-[#111111]">
            {showingEndCard ? (
              <div className="absolute inset-0 flex flex-col items-center justify-center bg-[#111111] px-6 text-center text-[#f4f3ef]">
                <p className="text-base font-semibold tracking-tight">{headline}</p>
                <p className="mt-2 text-xs text-[#b5b3ac]">{subline}</p>
                <p className="mono-meta mt-6 text-[9px] text-[#8a8880]">{footer}</p>
              </div>
            ) : (
              <>
                <div className="mono-meta flex items-center justify-between text-[8px] uppercase tracking-wider text-[#5a5a5a]">
                  <span>{activeCategoryLabel}</span>
                  <span>
                    {showingFinale
                      ? "3×3"
                      : `${String(Math.min(previewFrame + 1, sequence.length)).padStart(2, "0")} / ${String(sequence.length).padStart(2, "0")}`}
                  </span>
                </div>

                <div className="my-auto py-3">
                  {showingFinale ? (
                    <div className="grid grid-cols-3 gap-1">
                      {sequence.slice(0, 9).map((s) => (
                        <div
                          key={s.id}
                          className="aspect-[4/5] w-full overflow-hidden border border-black/10 bg-[#e9e8e3]"
                        >
                          <img
                            src={mediaUrlFor(s.images.w800, mediaBaseUrl)}
                            alt=""
                            className="h-full w-full object-cover"
                          />
                        </div>
                      ))}
                    </div>
                  ) : currentPlate ? (
                    <div className="aspect-[4/5] w-full overflow-hidden border border-black/15 bg-[#e9e8e3]">
                      <img
                        src={mediaUrlFor(currentPlate.images.w800, mediaBaseUrl)}
                        alt={currentPlate.taxonomy.bagOrigin || ""}
                        className="h-full w-full object-cover"
                      />
                    </div>
                  ) : (
                    <p className="text-center text-xs text-[#5a5a5a]">
                      No matching plates.
                    </p>
                  )}
                </div>

                <div className="mono-meta text-center text-[8px] text-[#5a5a5a]">
                  {footer}
                </div>
              </>
            )}
              </div>
              <input
                type="range"
                min={0}
                max={Math.max(0, totalPreviewSteps - 1)}
                value={Math.min(previewFrame, Math.max(0, totalPreviewSteps - 1))}
                onChange={(e) => {
                  setIsPlaying(false);
                  setPreviewFrame(Number(e.target.value));
                }}
                aria-label="Scrub reel preview frame"
                className="w-full accent-[var(--ink-primary)]"
              />
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
