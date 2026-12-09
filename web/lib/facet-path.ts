/**
 * Clean archive filter URLs: /origin/albert-heijn/color/blue.
 * One source for the Next.js archive grid, the specimen page links and the
 * Worker (routing, legacy ?origin= redirects, specimen HTML links).
 */

export type FacetAxis =
  | "neighborhood"
  | "origin"
  | "type"
  | "color"
  | "brand"
  | "integrity"
  | "state"
  | "facing"
  | "time"
  | "camera";

/** Path order. `query` is the old ?key= name, kept for redirects. */
export const FACET_AXES: readonly { axis: FacetAxis; segment: string; query: string }[] = [
  { axis: "neighborhood", segment: "neighborhood", query: "neighborhood" },
  { axis: "origin", segment: "origin", query: "origin" },
  { axis: "type", segment: "type", query: "type" },
  { axis: "color", segment: "color", query: "color" },
  { axis: "brand", segment: "brand", query: "brand" },
  { axis: "integrity", segment: "condition", query: "integrity" },
  { axis: "state", segment: "state", query: "state" },
  { axis: "facing", segment: "facing", query: "facing" },
  { axis: "time", segment: "time", query: "time" },
  { axis: "camera", segment: "camera", query: "camera" },
];

export type FacetValues = Partial<Record<FacetAxis, string>>;

/** "Oude Pijp" -> "oude-pijp", "albert-heijn" stays "albert-heijn". */
export function facetSlug(value: string): string {
  return value
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

/** Values in, path out. Values are slugged here. No filter gives "/". */
export function buildFacetPath(values: FacetValues): string {
  const parts: string[] = [];
  for (const { axis, segment } of FACET_AXES) {
    const raw = values[axis];
    const slug = raw ? facetSlug(raw) : "";
    if (slug) parts.push(segment, slug);
  }
  return parts.length > 0 ? `/${parts.join("/")}` : "/";
}

/** Slugs by axis for a facet path, or null when the path is not one. */
export function parseFacetPath(pathname: string): FacetValues | null {
  const segments = pathname.replace(/^\/+|\/+$/g, "").split("/").filter(Boolean);
  if (segments.length === 0 || segments.length % 2 !== 0) return null;
  const out: FacetValues = {};
  for (let i = 0; i < segments.length; i += 2) {
    const def = FACET_AXES.find((a) => a.segment === segments[i]);
    const slug = segments[i + 1];
    if (!def || !/^[a-z0-9-]+$/.test(slug) || out[def.axis]) return null;
    out[def.axis] = slug;
  }
  return out;
}

/** Facet values from the old ?origin=… query, or null when it has none. */
export function facetValuesFromQuery(params: URLSearchParams): FacetValues | null {
  const out: FacetValues = {};
  let found = false;
  for (const { axis, query } of FACET_AXES) {
    const value = params.get(query);
    if (value) {
      out[axis] = value;
      found = true;
    }
  }
  return found ? out : null;
}
