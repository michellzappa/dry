import type { Metadata } from "next";
import { MapPageView } from "@/components/PublicPages";
import { feedAlternateTypes } from "@/lib/feed";
import { alternateLanguagesFor, getSiteCopy } from "@/lib/i18n";

const siteCopy = getSiteCopy("en");

export const metadata: Metadata = {
  title: siteCopy.map.title,
  description: siteCopy.map.description,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/map",
    languages: alternateLanguagesFor("/map"),
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "en_US",
    title: siteCopy.map.title,
    description: siteCopy.map.description,
    url: "/map",
    images: [
      {
        url: "/og/map.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.map.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.map.title,
    description: siteCopy.map.description,
    images: ["/og/map.jpg"],
  },
};

export default function MapPage() {
  return <MapPageView locale="en" />;
}
