import type { Metadata } from "next";
import { AboutPageView } from "@/components/PublicPages";
import { feedAlternateTypes } from "@/lib/feed";
import { alternateLanguagesFor, getSiteCopy } from "@/lib/i18n";

const siteCopy = getSiteCopy("en");

export const metadata: Metadata = {
  title: siteCopy.about.title,
  description: siteCopy.about.description,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/about",
    languages: alternateLanguagesFor("/about"),
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "en_US",
    title: siteCopy.about.title,
    description: siteCopy.about.description,
    url: "/about",
    images: [
      {
        url: "/og/about.jpg",
        width: 1200,
        height: 630,
        alt: siteCopy.about.ogAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: siteCopy.about.title,
    description: siteCopy.about.description,
    images: ["/og/about.jpg"],
  },
};

export default function AboutPage() {
  return <AboutPageView locale="en" />;
}
