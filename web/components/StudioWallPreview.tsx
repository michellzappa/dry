"use client";

import { useMemo } from "react";
import { PrintPoster } from "@/components/PrintPoster";
import type { BundleSpecimen, TaxonomyCatalog } from "@/lib/schema";
import {
  type IssuedGrid,
  PRINT_SIZES,
  type StudioGrid,
  type StudioGridSize,
  buildPrintableGrids,
  gridPlateKey,
  printMetaFor,
} from "@/lib/studio-grids";

const SIZES: StudioGridSize[] = [4, 9, 16];
/** Wall gap between prints, in cm. */
const WALL_GAP_CM = 20;
interface StudioWallPreviewProps {
  specimens: BundleSpecimen[];
  taxonomy: TaxonomyCatalog;
  mediaBaseUrl: string;
  /** Family to hang; defaults to the largest family that fills a 4×4. */
  familyKey: string | null;
  issuedGrids: IssuedGrid[];
}

/** The three print sizes hung side by side, to scale, centred on one line. */
export function StudioWallPreview({
  specimens,
  taxonomy,
  mediaBaseUrl,
  familyKey,
  issuedGrids,
}: StudioWallPreviewProps) {
  const issuedFor = (grid: StudioGrid) => {
    const key = gridPlateKey(grid.plates.map((p) => p.id));
    return issuedGrids.find((g) => gridPlateKey(g.plateIds) === key) ?? null;
  };
  const prints = useMemo(() => {
    const bySize = SIZES.map((size) =>
      buildPrintableGrids(specimens, size, taxonomy, issuedGrids)
    );
    const key = familyKey ?? bySize[2][0]?.familyKey ?? null;
    return SIZES.map((size, i) => {
      const grids = bySize[i];
      const grid: StudioGrid | undefined =
        grids.find((g) => g.familyKey === key) ?? grids[0];
      return { size, grid };
    });
  }, [specimens, taxonomy, familyKey, issuedGrids]);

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
                {grid ? (
                  <PrintPoster
                    plates={grid.plates}
                    cols={Math.sqrt(size)}
                    meta={printMetaFor(grid, issuedFor(grid))}
                    mediaBaseUrl={mediaBaseUrl}
                  />
                ) : (
                  <p className="text-center text-xs text-[var(--ink-muted)]">No full grid.</p>
                )}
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
