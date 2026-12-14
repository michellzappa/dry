/**
 * 4-character print-safe short code derived deterministically from the first
 * 20 bits (5 hex chars) of a specimen UUID, using Crockford Base32 lowercase
 * (32^4 = 1,048,576 combinations; excludes i, l, o, u to avoid print ambiguity
 * and accidental words).
 */

const ALPHABET = "0123456789abcdefghjkmnpqrstvwxyz";
export const SHORT_CODE_RE = /^[0-9a-hjkmnp-tv-z]{4}$/i;

export function shortPrintCode(specimen: { id: string } | string): string {
  const raw = typeof specimen === "string" ? specimen : specimen.id;
  const hex = String(raw || "")
    .toLowerCase()
    .replace(/[^a-f0-9]/g, "");
  if (hex.length < 5) return hex;
  let value = parseInt(hex.slice(0, 5), 16);
  const chars = new Array<string>(4);
  for (let i = 3; i >= 0; i -= 1) {
    chars[i] = ALPHABET[value & 31];
    value >>= 5;
  }
  return chars.join("");
}
