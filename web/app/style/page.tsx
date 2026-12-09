import type { Metadata } from "next";
import { StyleStudy } from "@/components/StyleStudy";
import { loadTaxonomy } from "@/lib/archive";

export const metadata: Metadata = {
  title: "Style study | Dry",
  robots: { index: false, follow: false },
};

export default function StylePage() {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  return <StyleStudy taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} />;
}
