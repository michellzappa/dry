import type { Metadata } from "next";
import { ArchivePageView } from "@/components/PublicPages";
import { feedAlternateTypes } from "@/lib/feed";
import { alternateLanguagesFor, getSiteCopy } from "@/lib/i18n";

const siteCopy = getSiteCopy("nl");

export const metadata: Metadata = {
  title: siteCopy.home.title,
  description: siteCopy.home.description,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/nl",
    languages: alternateLanguagesFor("/"),
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "nl_NL",
    title: siteCopy.home.title,
    description: siteCopy.home.description,
    url: "/nl",
    images: [
      {
        url: "/og/index.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.home.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.home.title,
    description: siteCopy.home.description,
    images: ["/og/index.jpg"],
  },
};

export default function DutchArchivePage() {
  return <ArchivePageView locale="nl" />;
}
