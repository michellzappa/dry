import copy from "./listing-copy.json" with { type: "json" };

/**
 * A marketplace ad for one print (docs/08-editions.md). Facebook Marketplace
 * ads are answered by Muse, Meta's agent, so they say so and come with rules
 * to paste to it. Marktplaats ads are answered by mz.
 */

export type ListingChannel = "facebook" | "marktplaats";
export type ListingLocale = "nl" | "en";

export interface ListingFacts {
  /** Photos in the grid. */
  count: number;
  wCm: number;
  hCm: number;
  priceEur: number;
  facing: "left" | "right";
  /** Store id and name when the family is a store, else null. */
  origin: { id: string; name: string } | null;
  /** Bag colour id, used when there is no store. */
  colour: string | null;
  /** Bike brand name, or null when the photos carry no brand. */
  bike: string | null;
  /** dry.amsterdam/p/<code>, or null before release. */
  url: string | null;
}

const SOURCE_TAG: Record<ListingChannel, string> = {
  facebook: "fbm",
  marktplaats: "marktplaats",
};

function fill(template: string, values: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (_, key: string) => String(values[key] ?? ""));
}

/** [with article, without] for the bag of a family. */
function bagWords(facts: ListingFacts, locale: ListingLocale): [string, string] {
  const t = copy[locale];
  if (facts.origin) {
    const special = (t.origins as Record<string, string[]>)[facts.origin.id];
    if (special) return [special[0], special[1]];
    const name = { name: facts.origin.name };
    return [fill(t.bagStore, name), fill(t.bagStoreShort, name)];
  }
  const colour = { colour: (t.colours as Record<string, string>)[facts.colour ?? "other"] ?? "" };
  return [fill(t.bagColour, colour), fill(t.bagColourShort, colour)];
}

/** The print's address with the channel's source tag, or a placeholder. */
export function listingUrl(url: string | null, channel: ListingChannel): string {
  return url ? `${url}?src=${SOURCE_TAG[channel]}` : "dry.amsterdam/p/····";
}

export function listingText(
  facts: ListingFacts,
  channel: ListingChannel,
  locale: ListingLocale
): { title: string; body: string } {
  const t = copy[locale];
  const [bag, bagShort] = bagWords(facts, locale);
  const values = {
    count: facts.count,
    w: facts.wCm,
    h: facts.hCm,
    price: facts.priceEur,
    facing: t[facts.facing],
    bike: facts.bike ?? "",
    bag,
    bagShort,
    url: listingUrl(facts.url, channel),
  };
  const lines = [
    `${t.intro} ${fill(facts.bike ? t.photosBike : t.photos, values)}`,
    fill(t.edition, values),
    channel === "facebook" ? t.muse : t.fixed,
    fill(t.more, values),
  ];
  return { title: fill(t.title, values), body: lines.join("\n\n") };
}

/** Instructions mz pastes to Muse with a Facebook listing. */
export function museRules(facts: ListingFacts): string {
  return [
    "Rules for this listing:",
    `- The price is €${facts.priceEur}, shipping extra. Do not accept, suggest or counter offers.`,
    "- There is one print. Do not promise a second one or a reservation.",
    "- Do not share my address, my phone number or when I am home.",
    "- Do not publish or change the listing without my approval.",
    `- Send buyers to ${listingUrl(facts.url, "facebook")} to buy. Do not take payment.`,
    "- Answer in the buyer's language. Say in your first reply that you are Muse, an AI.",
    "- The picture is the print file, not a photo of the object. Say so if asked.",
    "- Ask me before you agree to hand it over in person.",
  ].join("\n");
}
