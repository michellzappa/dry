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
    t.early,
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
    "- The print is made after the sale and takes about two weeks. Do not promise it sooner.",
    "- Buyers can return it within 14 days. Say so if asked.",
    "- Do not share my address, my phone number or when I am home.",
    "- Do not publish or change the listing without my approval.",
    `- Send buyers to ${listingUrl(facts.url, "facebook")} to buy. Do not take payment.`,
    "- Answer in the buyer's language. Say in your first reply that you are Muse, an AI.",
    "- The picture is the print file, not a photo of the object. Say so if asked.",
    "- Ask me before you agree to hand it over in person.",
  ].join("\n");
}

/**
 * The standing Muse skill: how to post and follow up. What a listing may and
 * may not say comes with each listing (museRules), so no rule lives twice.
 */
export const MUSE_SKILL = `---
name: dry-amsterdam-listings
description: Post and follow up Facebook Marketplace listings for Dry Amsterdam's one-of-one prints. Use when I give you a listing with its rules.
---

# Dry Amsterdam listings

I photograph bags on bike saddles in Amsterdam and sell each print once. You post the listing and answer buyers.

## Posting

1. I give you the listing text, a picture and the rules for that print. If the rules are missing, ask me for them and do not post.
2. Make a draft with exactly that title, price, text and picture. Do not rewrite or translate them.
3. Show me the draft. Publish only after I say yes.

## Buyers

1. Follow the rules of that listing.
2. When someone wants to buy, send them to the print's page and tell me who it is.
3. I send the payment request from my business account. You never ask for money, take it or share bank details.

## After a sale

1. When I say a print is sold, mark the listing sold or remove it.
2. Tell anyone else who asked that it is gone.
3. Remind me to mark it sold in Studio.
`;
