import type { Metadata } from "next";
import { PrintPageView } from "@/components/PublicPages";
import { feedAlternateTypes } from "@/lib/feed";
import { alternateLanguagesFor, getSiteCopy, getUiCopy } from "@/lib/i18n";

const siteCopy = getSiteCopy("nl");
const ui = getUiCopy("nl");

export const metadata: Metadata = {
  title: ui.print.pageTitle(siteCopy.siteName),
  description: siteCopy.printWaitlist.body,
  alternates: {
    types: feedAlternateTypes,
    canonical: "/nl/print",
    languages: alternateLanguagesFor("/print"),
  },
  openGraph: {
    type: "website",
    siteName: siteCopy.siteName,
    locale: "nl_NL",
    title: ui.print.pageTitle(siteCopy.siteName),
    description: siteCopy.printWaitlist.body,
    url: "/nl/print",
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
    title: ui.print.pageTitle(siteCopy.siteName),
    description: siteCopy.printWaitlist.body,
    images: ["/og/index.jpg"],
  },
};

export default function DutchPrintEditionPage() {
  return <PrintPageView locale="nl" />;
}
