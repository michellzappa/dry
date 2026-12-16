"use client";

import { useMemo } from "react";
import { mediaUrlFor } from "@/lib/format";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import {
  PRINT_SIZES,
  type StudioGrid,
  type StudioGridSize,
  buildStudioGrids,
} from "@/lib/studio-grids";

const SIZES: StudioGridSize[] = [4, 9, 16];
/** Wall gap between prints, in cm. */
const WALL_GAP_CM = 20;
/** Print margin and cell gap as a share of print width, as in the PNG export. */
const PAD_PCT = (72 / 1080) * 100;
const GAP_CLASS: Record<StudioGridSize, string> = {
  4: "gap-[1.5%]",
  9: "gap-[1.1%]",
  16: "gap-[0.9%]",
};
const COLS_CLASS: Record<StudioGridSize, string> = {
  4: "grid-cols-2",
  9: "grid-cols-3",
  16: "grid-cols-4",
};

interface StudioWallPreviewProps {
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  /** Family to hang; defaults to the largest family that fills a 4×4. */
  familyKey: string | null;
}

/** The three print sizes hung side by side, to scale, centred on one line. */
export function StudioWallPreview({
  specimens,
  taxonomy,
  mediaBaseUrl,
  familyKey,
}: StudioWallPreviewProps) {
  const prints = useMemo(() => {
    const bySize = SIZES.map((size) => buildStudioGrids(specimens, size, taxonomy));
    const key = familyKey ?? bySize[2][0]?.familyKey ?? null;
    return SIZES.map((size, i) => {
      const grids = bySize[i];
      const grid: StudioGrid | undefined =
        grids.find((g) => g.familyKey === key) ?? grids[0];
      return { size, grid };
    });
  }, [specimens, taxonomy, familyKey]);

  const totalCm =
    SIZES.reduce((sum, s) => sum + PRINT_SIZES[s].wCm, 0) + WALL_GAP_CM * (SIZES.length - 1);
  const pct = (cm: number) => `${(cm / totalCm) * 100}%`;

  return (
    <div className="space-y-2">
      <p className="meta-label">To scale, side by side</p>
      <div className="border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-[4%] pb-[3%] pt-[5%]">
        <div className="flex items-center justify-between">
          {prints.map(({ size, grid }) => {
            const p = PRINT_SIZES[size];
            return (
              <figure key={size} className="m-0 space-y-2" style={{ width: pct(p.wCm) }}>
                <div
                  className="aspect-[4/5] w-full border border-black/10 bg-[#f4f3ef] shadow-sm"
                  style={{ padding: `${PAD_PCT}%` }}
                >
                  {grid ? (
                    <div className={`grid ${COLS_CLASS[size]} ${GAP_CLASS[size]}`}>
                      {grid.plates.map((plate) => (
                        <div
                          key={plate.id}
                          className="aspect-[4/5] overflow-hidden bg-[#e9e8e3]"
                        >
                          <img
                            src={mediaUrlFor(plate.images.w800, mediaBaseUrl)}
                            alt=""
                            loading="lazy"
                            className="h-full w-full object-cover"
                          />
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="text-center text-xs text-[#5a5a5a]">No full grid.</p>
                  )}
                </div>
                <figcaption className="mono-meta text-center text-[11px] text-[var(--ink-muted)]">
                  {Math.sqrt(size)}×{Math.sqrt(size)} · {p.wCm}×{p.hCm} cm
                  {grid ? ` · ${grid.label}` : ""}
                </figcaption>
              </figure>
            );
          })}
        </div>
        <div className="mt-6 flex items-center gap-2" aria-hidden="true">
          <div className="h-1.5 border-x border-b border-[var(--ink-muted)]" style={{ width: pct(100) }} />
          <span className="mono-meta text-[11px] text-[var(--ink-muted)]">1 m</span>
        </div>
      </div>
    </div>
  );
}
