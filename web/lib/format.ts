import type { BundleSpecimen, TaxonomyOption } from "./schema";

export function labelFor(
  value: string | null | undefined,
  options: TaxonomyOption[]
): string {
  if (!value) return "Unknown";
  const match = options.find(
    (opt) => opt.id.toLowerCase() === value.toLowerCase()
  );
  return match ? match.label : value;
}

export function mediaUrlFor(relativePath: string, mediaBaseUrl: string): string {
  const base = mediaBaseUrl.replace(/\/+$/, "");
  const cleanRel = relativePath.replace(/^\/+/, "");
  return `${base}/${cleanRel}`;
}

export function formatNeighborhood(specimen: BundleSpecimen): string {
  if (specimen.location.outsideAmsterdam) {
    return specimen.location.buurtName || "Outside Amsterdam";
  }
  const parts = [specimen.location.wijkName, specimen.location.buurtName].filter(
    (part): part is string => Boolean(part && part.trim().length > 0)
  );
  if (parts.length === 2 && parts[0] === parts[1]) {
    return parts[0];
  }
  if (parts.length > 0) {
    return parts.join(" / ");
  }
  return specimen.location.stadsdeelName || "Amsterdam";
}
