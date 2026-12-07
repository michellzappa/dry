import type { Metadata } from "next";
import Link from "next/link";
import {
  formatNeighborhood,
  formatSpecimenAlt,
  formatTagWithSource,
  formatTaxonomySummary,
  labelFor,
  loadBundle,
  loadTaxonomy,
  mediaUrlFor,
  publicSpecimenKey,
  sortSpecimensNewest,
} from "@/lib/archive";

export function generateStaticParams() {
  const bundle = loadBundle();
  if (bundle.specimens.length === 0) {
    return [{ slug: "_empty" }];
  }
  return sortSpecimensNewest(bundle.specimens).map((specimen) => ({
    slug: publicSpecimenKey(specimen),
  }));
}

export async function generateMetadata({
  params,
}: {
  params: Promise<{ slug: string }>;
}): Promise<Metadata> {
  const { slug } = await params;
  if (slug === "_empty") {
    return {
      title: "Empty Archive | Dry",
      robots: { index: false, follow: false },
    };
  }

  const bundle = loadBundle();
  const taxonomy = loadTaxonomy();
  const key = slug.toLowerCase();
  const specimen = bundle.specimens.find(
    (item) =>
      publicSpecimenKey(item) === key ||
      item.id.toLowerCase() === key ||
      item.slug.toLowerCase() === key
  );
  if (!specimen) {
    return { title: "Specimen Not Found | Dry" };
  }

  const place = formatNeighborhood(specimen);
  const capturedDay = specimen.capturedAt.slice(0, 10);

  return {
    title: `${place} (${capturedDay}) | Dry`,
    description: `${formatSpecimenAlt(specimen, taxonomy)}.`,
  };
}

export default async function SpecimenPage({
  params,
}: {
  params: Promise<{ slug: string }>;
}) {
  const { slug } = await params;
  const bundle = loadBundle();
  const taxonomy = loadTaxonomy();

  if (slug === "_empty") {
    return (
      <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8">
        <p className="text-sm text-[var(--ink-muted)]">
          No specimens are exported yet.
        </p>
        <Link href="/" className="mt-4 inline-block text-sm underline">
          Return to archive
        </Link>
      </div>
    );
  }

  const ordered = sortSpecimensNewest(bundle.specimens);
  const normalizedKey = slug.toLowerCase();
  const index = ordered.findIndex(
    (item) =>
      publicSpecimenKey(item) === normalizedKey ||
      item.id.toLowerCase() === normalizedKey ||
      item.slug.toLowerCase() === normalizedKey
  );
  const specimen = index >= 0 ? ordered[index] : undefined;

  if (!specimen) {
    return (
      <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8">
        <p className="text-sm text-[var(--ink-muted)]">
          Specimen was not found.
        </p>
        <Link href="/" className="mt-4 inline-block text-sm underline">
          Return to archive
        </Link>
      </div>
    );
  }

  const prev = index > 0 ? ordered[index - 1] : null;
  const next = index < ordered.length - 1 ? ordered[index + 1] : null;
  const publicKey = publicSpecimenKey(specimen);
  const place = formatNeighborhood(specimen);
  const capturedDay = specimen.capturedAt.slice(0, 10);
  const altText = formatSpecimenAlt(specimen, taxonomy);
  const taxonomySubtitle = formatTaxonomySummary(specimen, taxonomy, " on ");

  const img1600 = mediaUrlFor(specimen.images.w1600);
  const imgMaster = mediaUrlFor(specimen.images.master);

  const neighborhoodParts = [
    specimen.location.stadsdeelName,
    specimen.location.wijkName,
    specimen.location.buurtName,
  ].filter(Boolean);

  const origin = formatTagWithSource(
    specimen.taxonomy.bagOrigin,
    taxonomy.bagOrigin,
    specimen.ml?.bagOriginSource,
    specimen.ml?.bagOriginConfidence
  );
  const brand = formatTagWithSource(
    specimen.taxonomy.bikeBrand,
    taxonomy.bikeBrand,
    specimen.ml?.bikeBrandSource
  );
  const bagType = labelFor(specimen.taxonomy.bagType, taxonomy.bagType);
  const bagColor = formatTagWithSource(
    specimen.taxonomy.bagColor,
    taxonomy.bagColor,
    specimen.ml?.bagColorSource
  );
  const integrity = labelFor(specimen.taxonomy.integrity, taxonomy.integrity);
  const cameraProfile = labelFor(
    specimen.camera.profile,
    taxonomy.cameraProfile
  );

  const rows: Array<[string, string]> = [
    ["Captured", specimen.capturedAt.slice(0, 10)],
    [
      "Neighborhood",
      neighborhoodParts.length > 0
        ? neighborhoodParts.join(" / ")
        : "Outside Amsterdam",
    ],
    ["Bike brand", brand],
    ["Bag origin", origin],
    ["Bag type", bagType],
    ["Bag color", bagColor],
    ["Integrity", integrity],
    ...(specimen.ml?.ocrTokens && specimen.ml.ocrTokens.length > 0
      ? ([
          ["Detected text", specimen.ml.ocrTokens.slice(0, 6).join(", ")],
        ] as Array<[string, string]>)
      : []),
    ["Camera profile", cameraProfile],
    ["Camera", specimen.camera.cameraModel || "Unknown"],
    ["Lens", specimen.camera.lensModel || "Unknown"],
    [
      "Focal length",
      specimen.camera.focalLength35mm
        ? `${specimen.camera.focalLength35mm}mm (35mm eq)`
        : "Unknown",
    ],
    ["Aspect ratio", specimen.framing.aspectRatio],
    [
      "Optical long edge",
      `${specimen.framing.effectiveLongEdgePx} px${specimen.framing.belowResolutionFloor ? " (below print floor)" : ""}`,
    ],
    ["Source captures", String(specimen.captureCount)],
  ];

  const jsonLd = {
    "@context": "https://schema.org",
    "@type": "BreadcrumbList",
    itemListElement: [
      {
        "@type": "ListItem",
        position: 1,
        name: "Archive",
        item: "/",
      },
      {
        "@type": "ListItem",
        position: 2,
        name: place,
        item: `/specimen/${publicKey}`,
      },
    ],
  };

  return (
    <div className="space-y-8">
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: JSON.stringify(jsonLd) }}
      />

      <nav aria-label="Breadcrumb" className="text-xs text-[var(--ink-muted)]">
        <Link href="/" className="hover:text-[var(--ink-primary)]">
          Archive
        </Link>
        <span className="mx-2">/</span>
        <span className="text-[var(--ink-primary)]">{place}</span>
      </nav>

      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_360px]">
        <figure className="space-y-3">
          <div className="overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
            <img
              src={img1600}
              width={specimen.images.width}
              height={specimen.images.height}
              alt={altText}
              className="h-auto w-full object-contain"
            />
          </div>
          <figcaption className="mono-meta flex items-center justify-between text-xs text-[var(--ink-muted)]">
            <span>
              {specimen.images.width} x {specimen.images.height} px
            </span>
            <a
              href={imgMaster}
              className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
            >
              Full plate JPEG
            </a>
          </figcaption>
        </figure>

        <aside className="space-y-6">
          <div>
            <h1 className="text-xl font-semibold tracking-tight">{place}</h1>
            <p className="mt-1 text-sm text-[var(--ink-muted)]">
              {taxonomySubtitle
                ? `${capturedDay} · ${taxonomySubtitle}`
                : capturedDay}
            </p>
          </div>

          <dl className="divide-y divide-[var(--line-hairline)] border-y border-[var(--line-hairline)] text-xs">
            {rows.map(([label, value]) => (
              <div
                key={label}
                className="flex items-baseline justify-between gap-4 py-2"
              >
                <dt className="text-[var(--ink-muted)]">{label}</dt>
                <dd className="mono-meta text-right text-[var(--ink-primary)]">
                  {value}
                </dd>
              </div>
            ))}
          </dl>

          {specimen.notes && (
            <div className="rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-3 text-xs text-[var(--ink-primary)]">
              <p className="mb-1 font-medium text-[var(--ink-muted)]">Notes</p>
              <p>{specimen.notes}</p>
            </div>
          )}

          <div className="flex items-center justify-between pt-2 text-xs">
            {prev ? (
              <Link
                href={`/specimen/${publicSpecimenKey(prev)}`}
                className="mono-meta rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 hover:border-[var(--ink-primary)]"
              >
                Previous
              </Link>
            ) : (
              <span />
            )}

            {next ? (
              <Link
                href={`/specimen/${publicSpecimenKey(next)}`}
                className="mono-meta rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 hover:border-[var(--ink-primary)]"
              >
                Next
              </Link>
            ) : (
              <span />
            )}
          </div>
        </aside>
      </div>
    </div>
  );
}
