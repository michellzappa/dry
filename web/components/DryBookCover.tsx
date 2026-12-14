"use client";

import { useMemo } from "react";
import { useLiveArchive } from "@/components/LiveArchiveProvider";
import { mediaUrlFor } from "@/lib/format";
import siteCopy from "@/lib/site-copy.json";

interface DryBookCoverProps {
  /** Optional specific specimen ID to feature on the cover; defaults to a crisp hand-labeled plate. */
  coverSpecimenId?: string | null;
  mediaBaseUrl?: string;
  size?: "sm" | "md" | "lg";
  className?: string;
}

export function DryBookCover({
  coverSpecimenId = null,
  mediaBaseUrl = "/media",
  size = "md",
  className = "",
}: DryBookCoverProps) {
  const { bundle } = useLiveArchive();

  const coverSpecimen = useMemo(() => {
    const list = bundle.specimens;
    if (list.length === 0) return null;
    if (coverSpecimenId) {
      const exact = list.find((s) => s.id === coverSpecimenId);
      if (exact) return exact;
    }
    // Pick a crisp, high-res hand-labeled plate as a stable default cover plate.
    const ranked = [...list].sort((a, b) => {
      const score = (s: (typeof list)[number]) =>
        (s.framing.belowResolutionFloor ? 0 : 1000) +
        (s.ml?.bagOriginSource === "human" ? 200 : 0) +
        (s.taxonomy.bagOrigin === "albert-heijn" ? 50 : 0) +
        Math.min(200, Math.round(s.framing.effectiveLongEdgePx / 20));
      const diff = score(b) - score(a);
      return diff !== 0 ? diff : a.id.localeCompare(b.id);
    });
    return ranked[0] ?? null;
  }, [bundle.specimens, coverSpecimenId]);

  const sizeClass =
    size === "sm"
      ? "w-24 p-2.5"
      : size === "lg"
        ? "w-full max-w-[260px] p-5"
        : "w-32 sm:w-40 p-3 sm:p-3.5";

  const titleClass =
    size === "sm"
      ? "text-[8px] leading-none"
      : size === "lg"
        ? "text-sm leading-tight"
        : "text-[10px] sm:text-xs leading-tight";

  const metaClass =
    size === "sm"
      ? "text-[5.5px]"
      : size === "lg"
        ? "text-[9px]"
        : "text-[7px] sm:text-[8px]";

  const yearSpan = useMemo(() => {
    const years = bundle.specimens
      .map((s) => Number(s.capturedAt.slice(0, 4)))
      .filter((y) => Number.isFinite(y) && y >= 2000)
      .sort((a, b) => a - b);
    if (years.length === 0) return null;
    const first = years[0];
    const last = years[years.length - 1];
    return first === last ? `${first}` : `${first}-${last}`;
  }, [bundle.specimens]);

  const plateUrl = coverSpecimen
    ? mediaUrlFor(
        size === "lg" ? coverSpecimen.images.w1600 : coverSpecimen.images.w800,
        mediaBaseUrl
      )
    : null;

  return (
    <div
      className={`relative aspect-[4/5] shrink-0 select-none overflow-hidden rounded-r-sm rounded-l-[2px] bg-[#f4f3ef] text-[#111111] shadow-[0_10px_30px_-8px_rgba(0,0,0,0.45)] ring-1 ring-black/10 dark:shadow-[0_10px_30px_-6px_rgba(0,0,0,0.9)] dark:ring-white/15 ${sizeClass} ${className}`}
      aria-label={`${siteCopy.siteName} Volume I book cover`}
    >
      <div className="flex h-full w-full flex-col justify-between gap-1 pl-[5%]">
        {/* Top Swiss title block */}
        <div className="flex shrink-0 items-baseline justify-between gap-1">
          <span className={`font-semibold tracking-tight ${titleClass}`}>
            {siteCopy.siteName}
          </span>
          <span className={`mono-meta uppercase tracking-widest text-[#6b6b6b] ${metaClass}`}>
            Vol. I
          </span>
        </div>

        {/* Center framed 4:5 plate */}
        <div className="flex min-h-0 flex-1 items-center justify-center py-[4%]">
          <div className="aspect-[4/5] h-full max-h-full max-w-full overflow-hidden border border-black/10 bg-[#e9e8e3]">
            {plateUrl && (
              <img
                src={plateUrl}
                alt=""
                loading="lazy"
                className="h-full w-full object-cover"
              />
            )}
          </div>
        </div>

        {/* Bottom colophon line */}
        <div className={`mono-meta flex shrink-0 items-baseline justify-between uppercase tracking-widest text-[#6b6b6b] ${metaClass}`}>
          <span>{siteCopy.authorName}</span>
          {yearSpan && <span>{yearSpan}</span>}
        </div>
      </div>

      {/* Spine: a light edge and a crease on the left, so it reads as a book. */}
      <span
        aria-hidden="true"
        className="pointer-events-none absolute inset-y-0 left-0 w-[7%] bg-gradient-to-r from-white/25 via-white/5 to-black/30"
      />
    </div>
  );
}
