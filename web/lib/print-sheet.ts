import { drawQr, qrModules } from "@/lib/qr";
import { drawCoverImage } from "@/lib/studio-filter";
import { PRINT_FOOTER, type PrintMeta, printLayout } from "@/lib/studio-grids";

/**
 * Canvas drawing of a print, shared by the print file and the listing image.
 * Geometry comes from printLayout, as on the on-screen PrintPoster.
 */

/** The line under the grid: name left, short address and QR code right. */
export function drawPrintFooter(
  ctx: CanvasRenderingContext2D,
  meta: PrintMeta,
  W: number,
  cols: number,
  left: number,
  width: number
) {
  const top = printLayout(cols).footerTop * W;
  const fh = PRINT_FOOTER.height * W;
  const right = left + width;
  if (meta.qrUrl) drawQr(ctx, qrModules(meta.qrUrl), right - fh, top, fh);
  ctx.fillStyle = "#5a5a5a";
  ctx.font = `500 ${Math.round(PRINT_FOOTER.code * W)}px ui-monospace, SFMono-Regular, Menlo, monospace`;
  ctx.textBaseline = "bottom";
  ctx.textAlign = "left";
  ctx.fillText(meta.name, left, top + fh);
  if (meta.label) {
    ctx.textAlign = "right";
    ctx.fillText(meta.label, right - fh - Math.round((14 / 1080) * W), top + fh);
  }
}

/**
 * The square picture of a marketplace ad: the print sheet on a grey ground.
 * It is the print file, not a photo of a printed object.
 */
export function drawListingImage(
  canvas: HTMLCanvasElement,
  imgs: HTMLImageElement[],
  cols: number,
  meta: PrintMeta
) {
  const side = 2048;
  canvas.width = side;
  canvas.height = side;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("Canvas unavailable");
  ctx.fillStyle = "#e9e8e3";
  ctx.fillRect(0, 0, side, side);

  const W = Math.round(side * 0.72);
  const H = Math.round(W * 1.25);
  ctx.translate(Math.round((side - W) / 2), Math.round((side - H) / 2));
  ctx.fillStyle = "#ffffff";
  ctx.fillRect(0, 0, W, H);

  const g = printLayout(cols);
  const cellW = Math.round(g.cellW * W);
  const cellH = Math.round(g.cellH * W);
  const gap = Math.round(g.gap * W);
  const left = Math.round(g.left * W);
  const top = Math.round(g.top * W);
  imgs.forEach((img, i) => {
    const x = left + (i % cols) * (cellW + gap);
    const y = top + Math.floor(i / cols) * (cellH + gap);
    drawCoverImage(ctx, img, x, y, cellW, cellH);
  });
  drawPrintFooter(ctx, meta, W, cols, left, cellW * cols + gap * (cols - 1));
  ctx.setTransform(1, 0, 0, 1, 0, 0);
}
