import type { Metadata } from "next";
import { PrintsPageView } from "@/components/PublicPages";
import { feedAlternateTypes } from "@/lib/feed";
import { alternateLanguagesFor, getSiteCopy, getUiCopy } from "@/lib/i18n";

const siteCopy = getSiteCopy("en");
const copy = getUiCopy("en").prints;
const title = `Prints | ${siteCopy.siteName}`;

export const metadata: Metadata = {
  title,
  description: copy.description,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/prints",
    languages: alternateLanguagesFor("/prints"),
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "en_US",
    title,
    description: copy.description,
    url: "/prints",
    images: [{ url: "/og/index.jpg", width: 1200, height: 630, alt: siteCopy.home.ogAlt }],
  },
  twitter: {
    card: "summary_large_image",
    title,
    description: copy.description,
    images: ["/og/index.jpg"],
  },
};

export default function PrintsPage() {
  return <PrintsPageView locale="en" />;
}
