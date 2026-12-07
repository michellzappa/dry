import type { Metadata } from "next";
import Link from "next/link";
import {
  formatNeighborhood,
  labelFor,
  loadBundle,
  loadTaxonomy,
  mediaUrlFor,
} from "@/lib/archive";

export function generateStaticParams() {
  const bundle = loadBundle();
  if (bundle.specimens.length === 0) {
    return [{ slug: "_empty" }];
  }
  return bundle.specimens.map((specimen) => ({
    slug: specimen.slug,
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
  const specimen = bundle.specimens.find((item) => item.slug === slug);
  if (!specimen) {
    return { title: "Specimen Not Found | Dry" };
  }

  const origin = labelFor(specimen.taxonomy.bagOrigin, taxonomy.bagOrigin);
  const brand = labelFor(specimen.taxonomy.bikeBrand, taxonomy.bikeBrand);
  const place = formatNeighborhood(specimen);

  return {
    title: `${specimen.slug} | Dry`,
    description: `${origin} cover on a ${brand} bicycle in ${place}.`,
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

  const index = bundle.specimens.findIndex((item) => item.slug === slug);
  const specimen = index >= 0 ? bundle.specimens[index] : undefined;

  if (!specimen) {
    return (
      <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-8">
        <p className="text-sm text-[var(--ink-muted)]">
          Specimen {slug} was not found.
        </p>
        <Link href="/" className="mt-4 inline-block text-sm underline">
          Return to archive
        </Link>
      </div>
    );
  }

  const prev = index > 0 ? bundle.specimens[index - 1] : null;
  const next =
    index < bundle.specimens.length - 1 ? bundle.specimens[index + 1] : null;

  const img1600 = mediaUrlFor(specimen.images.w1600);
  const imgMaster = mediaUrlFor(specimen.images.master);

  const neighborhoodParts = [
    specimen.location.stadsdeelName,
    specimen.location.wijkName,
    specimen.location.buurtName,
  ].filter(Boolean);

  const origin = labelFor(specimen.taxonomy.bagOrigin, taxonomy.bagOrigin);
  const brand = labelFor(specimen.taxonomy.bikeBrand, taxonomy.bikeBrand);
  const bagType = labelFor(specimen.taxonomy.bagType, taxonomy.bagType);
  const bagColor = labelFor(specimen.taxonomy.bagColor, taxonomy.bagColor);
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
        name: specimen.slug,
        item: `/specimen/${specimen.slug}`,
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
        <span className="mono-meta text-[var(--ink-primary)]">
          {specimen.slug}
        </span>
      </nav>

      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_360px]">
        <figure className="space-y-3">
          <div className="overflow-hidden rounded-sm border border-[var(--line-hairline)] bg-[var(--bg-surface)]">
            <img
              src={img1600}
              width={specimen.images.width}
              height={specimen.images.height}
              alt={`${specimen.slug}: ${origin} bag on ${brand} bicycle in ${formatNeighborhood(specimen)}`}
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
            <h1 className="mono-meta text-xl font-semibold">{specimen.slug}</h1>
            <p className="mt-1 text-sm text-[var(--ink-muted)]">
              {origin} on {brand}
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
                href={`/specimen/${prev.slug}`}
                className="mono-meta rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 hover:border-[var(--ink-primary)]"
              >
                Prev: {prev.slug}
              </Link>
            ) : (
              <span />
            )}

            {next ? (
              <Link
                href={`/specimen/${next.slug}`}
                className="mono-meta rounded border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-3 py-1.5 hover:border-[var(--ink-primary)]"
              >
                Next: {next.slug}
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
