import type { Metadata } from "next";
import Link from "next/link";
import {
  BIKE_STATE_FALLBACK_OPTIONS,
  SADDLE_FACING_FALLBACK_OPTIONS,
  TIME_OF_DAY_OPTIONS,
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
  timeOfDayFor,
} from "@/lib/archive";
import { contactHref } from "@/lib/contact";
import { buildFacetPath } from "@/lib/facet-path";
import siteCopy from "@/lib/site-copy.json";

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
      title: `Empty Archive | ${siteCopy.siteName}`,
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
    return { title: `Specimen Not Found | ${siteCopy.siteName}` };
  }

  const place = formatNeighborhood(specimen);
  const capturedDay = specimen.capturedAt.slice(0, 10);
  const title = `${place} (${capturedDay}) | ${siteCopy.siteName}`;
  const description = `${formatSpecimenAlt(specimen, taxonomy)}.`;
  const imageUrl = mediaUrlFor(specimen.images.w800);
  const publicKey = publicSpecimenKey(specimen);

  return {
    title,
    description,
    openGraph: {
      type: "article",
      title,
      description,
      url: `/specimen/${publicKey}`,
      images: [{ url: imageUrl }],
    },
    twitter: {
      card: "summary_large_image",
      title,
      description,
      images: [imageUrl],
    },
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
  const bikeState = specimen.taxonomy.bikeState
    ? labelFor(
        specimen.taxonomy.bikeState,
        taxonomy.bikeState ?? BIKE_STATE_FALLBACK_OPTIONS
      )
    : null;
  const saddleFacing = specimen.taxonomy.saddleFacing
    ? labelFor(
        specimen.taxonomy.saddleFacing,
        taxonomy.saddleFacing ?? SADDLE_FACING_FALLBACK_OPTIONS
      )
    : null;
  const timeOfDayBucket = timeOfDayFor(specimen.capturedAt);
  const timeOfDayLabel = timeOfDayBucket
    ? labelFor(timeOfDayBucket, TIME_OF_DAY_OPTIONS)
    : null;
  const cameraProfile = labelFor(
    specimen.camera.profile,
    taxonomy.cameraProfile
  );

  const rawColorHex = specimen.ml?.dominantColorHex;
  const validColorHex =
    rawColorHex && /^#[0-9a-fA-F]{6}$/.test(rawColorHex) ? rawColorHex : null;
  const hasCoords =
    typeof specimen.location.latitude === "number" &&
    typeof specimen.location.longitude === "number";
  const neighborhoodText =
    neighborhoodParts.length > 0
      ? neighborhoodParts.join(" / ")
      : "Outside Amsterdam";

  const filterLinkClass =
    "underline underline-offset-2 decoration-[var(--line-hairline)] hover:decoration-[var(--ink-primary)]";

  const rows: Array<{ label: string; content: React.ReactNode }> = [
    { label: "Captured", content: specimen.capturedAt.slice(0, 10) },
    ...(timeOfDayBucket && timeOfDayLabel
      ? [
          {
            label: "Time of day",
            content: (
              <Link
                href={buildFacetPath({ time: timeOfDayBucket })}
                className={filterLinkClass}
              >
                {timeOfDayLabel}
              </Link>
            ),
          },
        ]
      : []),
    {
      label: "Neighborhood",
      content: (
        <>
          <span>{neighborhoodText}</span>
          {hasCoords && (
            <Link href={`/map?plate=${publicKey}`} className={`ml-2 ${filterLinkClass}`}>
              Map
            </Link>
          )}
        </>
      ),
    },
    {
      label: "Bike brand",
      content: specimen.taxonomy.bikeBrand ? (
        <Link
          href={buildFacetPath({ brand: specimen.taxonomy.bikeBrand })}
          className={filterLinkClass}
        >
          {brand}
        </Link>
      ) : (
        brand
      ),
    },
    {
      label: "Bag origin",
      content: specimen.taxonomy.bagOrigin ? (
        <Link
          href={buildFacetPath({ origin: specimen.taxonomy.bagOrigin })}
          className={filterLinkClass}
        >
          {origin}
        </Link>
      ) : (
        origin
      ),
    },
    { label: "Bag type", content: bagType },
    {
      label: "Bag color",
      content: (
        <span className="inline-flex items-center justify-end gap-1.5">
          {validColorHex && (
            <span
              aria-hidden="true"
              className="inline-block h-2 w-2 rounded-full border border-[var(--line-hairline)]"
              style={{ backgroundColor: validColorHex }}
            />
          )}
          {specimen.taxonomy.bagColor ? (
            <Link
              href={buildFacetPath({ color: specimen.taxonomy.bagColor })}
              className={filterLinkClass}
            >
              {bagColor}
            </Link>
          ) : (
            <span>{bagColor}</span>
          )}
        </span>
      ),
    },
    { label: "Integrity", content: integrity },
    ...(specimen.taxonomy.bikeState && bikeState
      ? [
          {
            label: "Bike state",
            content: (
              <Link
                href={buildFacetPath({ state: specimen.taxonomy.bikeState })}
                className={filterLinkClass}
              >
                {bikeState}
              </Link>
            ),
          },
        ]
      : []),
    ...(specimen.taxonomy.saddleFacing && saddleFacing
      ? [
          {
            label: "Facing",
            content: (
              <Link
                href={buildFacetPath({ facing: specimen.taxonomy.saddleFacing })}
                className={filterLinkClass}
              >
                {saddleFacing}
              </Link>
            ),
          },
        ]
      : []),
    ...(specimen.ml?.ocrTokens && specimen.ml.ocrTokens.length > 0
      ? [
          {
            label: "Detected text",
            content: specimen.ml.ocrTokens.slice(0, 6).join(", "),
          },
        ]
      : []),
    { label: "Camera profile", content: cameraProfile },
    { label: "Camera", content: specimen.camera.cameraModel || "Unknown" },
    { label: "Lens", content: specimen.camera.lensModel || "Unknown" },
    {
      label: "Focal length",
      content: specimen.camera.focalLength35mm
        ? `${specimen.camera.focalLength35mm}mm (35mm eq)`
        : "Unknown",
    },
    { label: "Aspect ratio", content: specimen.framing.aspectRatio },
    {
      label: "Optical long edge",
      content: `${specimen.framing.effectiveLongEdgePx} px${specimen.framing.belowResolutionFloor ? " (below print floor)" : ""}`,
    },
    { label: "Source captures", content: String(specimen.captureCount) },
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
          <figcaption className="mono-meta flex flex-wrap items-center justify-between gap-2 text-xs text-[var(--ink-muted)]">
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
            {rows.map((row) => (
              <div
                key={row.label}
                className="flex items-baseline justify-between gap-4 py-2"
              >
                <dt className="text-[var(--ink-muted)]">{row.label}</dt>
                <dd className="mono-meta text-right text-[var(--ink-primary)]">
                  {row.content}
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

          <a href={contactHref(`/specimen/${publicKey}`)} className="text-action inline-block">
            {siteCopy.reportMistake}
          </a>

          <div className="flex items-center justify-between pt-2 text-xs">
            {prev ? (
              <Link
                href={`/specimen/${publicSpecimenKey(prev)}`}
                className="action"
              >
                Previous
              </Link>
            ) : (
              <span />
            )}

            {next ? (
              <Link
                href={`/specimen/${publicSpecimenKey(next)}`}
                className="action"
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
