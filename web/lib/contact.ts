import siteCopy from "./site-copy.json" with { type: "json" };

/**
 * Contact goes to the one form on michellzappa.com/about, which posts to the
 * hq contact form on Starlings. `from=dry` names this site in mz's thread;
 * `about` prefills the message with the sighting a report is about.
 */
export function contactHref(aboutPath?: string): string {
  const params = new URLSearchParams({ from: "dry" });
  if (aboutPath) params.set("about", `${siteCopy.siteUrl}${aboutPath}`);
  return `${siteCopy.contactUrl}?${params.toString()}#contact`;
}
