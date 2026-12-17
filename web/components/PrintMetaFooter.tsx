"use client";

import { useMemo } from "react";
import { qrModules, qrSvgPath } from "@/lib/qr";
import { PRINT_FOOTER, type PrintMeta } from "@/lib/studio-grids";

const cqw = (share: number) => `${share * 100}cqw`;

/**
 * What is printed under a grid: the artist's name bottom left, its short
 * address and a QR code to it bottom right. Sized in container units so it scales with the print; the parent
 * must set `container-type: inline-size`.
 */
export function PrintMetaFooter({ meta }: { meta: PrintMeta }) {
  const qr = useMemo(() => (meta.qrUrl ? qrModules(meta.qrUrl) : null), [meta.qrUrl]);
  const n = qr ? qr.length + 2 : 0;
  return (
    <div
      className="mono-meta flex items-end text-[#5a5a5a]"
      style={{
        height: cqw(PRINT_FOOTER.height),
        marginTop: cqw(PRINT_FOOTER.gapAboveGrid),
        gap: cqw(14 / 1080),
      }}
    >
      <span className="mr-auto leading-none" style={{ fontSize: cqw(PRINT_FOOTER.code) }}>
        {meta.name}
      </span>
      {meta.label && (
        <span className="leading-none" style={{ fontSize: cqw(PRINT_FOOTER.code) }}>
          {meta.label}
        </span>
      )}
      {qr ? (
        <svg
          xmlns="http://www.w3.org/2000/svg"
          viewBox={`0 0 ${n} ${n}`}
          shapeRendering="crispEdges"
          className="aspect-square h-full shrink-0 bg-white"
          role="img"
          aria-label={`QR code for ${meta.qrUrl}`}
        >
          <path fill="#111111" d={qrSvgPath(qr)} />
        </svg>
      ) : (
        <div className="aspect-square h-full shrink-0 border border-dashed border-black/30" />
      )}
    </div>
  );
}
