"use client";

import { PrintMetaFooter } from "@/components/PrintMetaFooter";
import { mediaUrlFor } from "@/lib/format";
import type { BundleSpecimen } from "@/lib/schema";
import { type PrintMeta, printLayout } from "@/lib/studio-grids";

const cqw = (share: number) => `${share * 100}cqw`;

/** One print as it comes off the printer: photos on white paper, code and QR code. */
export function PrintPoster({
  plates,
  cols,
  meta,
  mediaBaseUrl,
}: {
  plates: BundleSpecimen[];
  cols: number;
  meta: PrintMeta;
  mediaBaseUrl: string;
}) {
  const g = printLayout(cols);
  return (
    <div
      className="relative aspect-[4/5] w-full border border-black/10 bg-white shadow-sm"
      style={{ containerType: "inline-size" }}
    >
      <div
        className="absolute grid"
        style={{
          left: cqw(g.left),
          top: cqw(g.top),
          width: cqw(g.gridW),
          gap: cqw(g.gap),
          gridTemplateColumns: `repeat(${cols}, minmax(0, 1fr))`,
        }}
      >
        {plates.map((plate) => (
          <div key={plate.id} className="aspect-[4/5] overflow-hidden bg-[#e9e8e3]">
            <img
              src={mediaUrlFor(plate.images.w800, mediaBaseUrl)}
              alt=""
              loading="lazy"
              className="h-full w-full object-cover"
            />
          </div>
        ))}
      </div>
      <div
        className="absolute"
        style={{ left: cqw(g.left), top: cqw(g.footerTop - 18 / 1080), width: cqw(g.gridW) }}
      >
        <PrintMetaFooter meta={meta} />
      </div>
    </div>
  );
}
