import qrcode from "qrcode-generator";

/** QR modules for a URL, medium error correction. true = dark. */
export function qrModules(text: string): boolean[][] {
  const qr = qrcode(0, "M");
  qr.addData(text);
  qr.make();
  const n = qr.getModuleCount();
  return Array.from({ length: n }, (_, r) =>
    Array.from({ length: n }, (_, c) => qr.isDark(r, c))
  );
}

/** SVG path data for a QR code, one unit per module, with a 1-module margin. */
export function qrSvgPath(modules: boolean[][]): string {
  const parts: string[] = [];
  modules.forEach((row, r) => {
    row.forEach((dark, c) => {
      if (dark) parts.push(`M${c + 1} ${r + 1}h1v1h-1z`);
    });
  });
  return parts.join("");
}

/** Draws a QR code with a white quiet zone into the square (x, y, size). */
export function drawQr(
  ctx: CanvasRenderingContext2D,
  modules: boolean[][],
  x: number,
  y: number,
  size: number
) {
  const n = modules.length + 2;
  const cell = size / n;
  ctx.fillStyle = "#ffffff";
  ctx.fillRect(x, y, size, size);
  ctx.fillStyle = "#111111";
  modules.forEach((row, r) => {
    row.forEach((dark, c) => {
      if (!dark) return;
      ctx.fillRect(
        Math.floor(x + (c + 1) * cell),
        Math.floor(y + (r + 1) * cell),
        Math.ceil(cell),
        Math.ceil(cell)
      );
    });
  });
}
