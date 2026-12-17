/**
 * Tags a canvas PNG for print: an sRGB chunk (plus gAMA for older readers)
 * and, for print files, a pHYs chunk with the print resolution. Canvas PNGs
 * carry neither, so a lab reads them as 72 dpi with no colour space.
 */

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n += 1) {
    let c = n;
    for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff;
  for (let i = 0; i < bytes.length; i += 1) c = CRC_TABLE[(c ^ bytes[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type: string, data: Uint8Array): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(12 + data.length);
  const view = new DataView(out.buffer);
  view.setUint32(0, data.length);
  for (let i = 0; i < 4; i += 1) out[4 + i] = type.charCodeAt(i);
  out.set(data, 8);
  view.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)));
  return out;
}

function uint32(...values: number[]): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(values.length * 4);
  const view = new DataView(out.buffer);
  values.forEach((v, i) => view.setUint32(i * 4, v));
  return out;
}

/** Chunk types before the first IDAT. */
function headerChunkTypes(bytes: Uint8Array): Set<string> {
  const types = new Set<string>();
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let offset = 8;
  while (offset + 8 <= bytes.length) {
    const length = view.getUint32(offset);
    const type = String.fromCharCode(...bytes.subarray(offset + 4, offset + 8));
    if (type === "IDAT") break;
    types.add(type);
    offset += 12 + length;
  }
  return types;
}

const PNG_SIGNATURE = [137, 80, 78, 71, 13, 10, 26, 10];
/** Signature (8) + IHDR chunk (4 length + 4 type + 13 data + 4 CRC). */
const IHDR_END = 33;

export async function tagPng(blob: Blob, dpi?: number): Promise<Blob> {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  if (!PNG_SIGNATURE.every((b, i) => bytes[i] === b)) return blob;
  const present = headerChunkTypes(bytes);
  const extra: Uint8Array<ArrayBuffer>[] = [];
  if (!present.has("sRGB") && !present.has("iCCP")) {
    // Rendering intent 0 (perceptual); gAMA 1/2.2 as the PNG spec pairs it.
    extra.push(chunk("sRGB", new Uint8Array([0])));
    if (!present.has("gAMA")) extra.push(chunk("gAMA", uint32(45455)));
  }
  if (dpi && !present.has("pHYs")) {
    const perMetre = Math.round(dpi / 0.0254);
    extra.push(chunk("pHYs", new Uint8Array([...uint32(perMetre, perMetre), 1])));
  }
  if (extra.length === 0) return blob;
  return new Blob([bytes.subarray(0, IHDR_END), ...extra, bytes.subarray(IHDR_END)], {
    type: "image/png",
  });
}
