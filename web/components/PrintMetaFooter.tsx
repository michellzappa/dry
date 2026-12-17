"use client";

import { useMemo } from "react";
import { qrModules, qrSvgPath } from "@/lib/qr";
import { PRINT_FOOTER, type PrintMeta } from "@/lib/studio-grids";

const cqw = (share: number) => `${share * 100}cqw`;

/**
 * The metadata block printed under a grid. Sized in container units so it
 * scales with the print; the parent must set `container-type: inline-size`.
 */
export function PrintMetaFooter({ meta }: { meta: PrintMeta }) {
  const qr = useMemo(() => (meta.qrUrl ? qrModules(meta.qrUrl) : null), [meta.qrUrl]);
  const n = qr ? qr.length + 2 : 0;
  return (
    <div
      className="mono-meta flex items-center justify-between text-[#5a5a5a]"
      style={{ height: cqw(PRINT_FOOTER.height), marginTop: cqw(PRINT_FOOTER.gapAboveGrid) }}
    >
      <div className="min-w-0 leading-snug">
        <p className="font-semibold text-[#111111]" style={{ fontSize: cqw(PRINT_FOOTER.title) }}>
          {meta.title}
        </p>
        {meta.lines.map((line) => (
          <p key={line} className="truncate" style={{ fontSize: cqw(PRINT_FOOTER.line) }}>
            {line}
          </p>
        ))}
      </div>
      <div className="flex h-full shrink-0 items-center" style={{ gap: cqw(14 / 1080) }}>
        {meta.url && (
          <span style={{ fontSize: cqw(PRINT_FOOTER.line) }}>{meta.url}</span>
        )}
        {qr ? (
          <svg
            xmlns="http://www.w3.org/2000/svg"
            viewBox={`0 0 ${n} ${n}`}
            shapeRendering="crispEdges"
            className="aspect-square h-full bg-white"
            role="img"
            aria-label={`QR code for ${meta.qrUrl}`}
          >
            <path fill="#111111" d={qrSvgPath(qr)} />
          </svg>
        ) : meta.noQr ? null : (
          <div className="aspect-square h-full border border-dashed border-black/30" />
        )}
      </div>
    </div>
  );
}
