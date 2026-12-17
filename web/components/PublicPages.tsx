import Link from "next/link";
import { AboutStatsClient } from "@/components/AboutStatsClient";
import { AmsterdamMapClient } from "@/components/AmsterdamMapClient";
import { ArchiveGridClient } from "@/components/ArchiveGridClient";
import { BookPreviewClient } from "@/components/BookPreviewClient";
import { PrintWaitlistForm } from "@/components/PrintWaitlistForm";
import { PrintsClient } from "@/components/PrintsClient";
import { loadTaxonomy } from "@/lib/archive";
import { FEED_PATH } from "@/lib/feed";
import {
  type Locale,
  getSiteCopy,
  getUiCopy,
  localizePath,
} from "@/lib/i18n";

export function ArchivePageView({ locale = "en" }: { locale?: Locale }) {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  const siteCopy = getSiteCopy(locale);

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          {siteCopy.home.heading}
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-[var(--ink-muted)]">
          {siteCopy.home.intro}
        </p>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
          <Link
            href={localizePath("/print", locale)}
            className="text-action inline-block"
          >
            {locale === "nl" ? "Boek Deel I" : "Volume I book"}
          </Link>
          <a href={FEED_PATH} className="text-action inline-block">
            {siteCopy.home.feedCta}
          </a>
          <a
            href={siteCopy.instagramUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="text-action inline-block"
          >
            {siteCopy.home.instagramCta}
          </a>
        </div>
      </section>

      <ArchiveGridClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale={locale}
      />
    </div>
  );
}

export function PrintsPageView({ locale = "en" }: { locale?: Locale }) {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  const copy = getUiCopy(locale).prints;

  return (
    <div className="max-w-2xl space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">{copy.heading}</h1>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">{copy.intro}</p>
      </section>

      <PrintsClient taxonomy={taxonomy} mediaBaseUrl={mediaBaseUrl} locale={locale} />
    </div>
  );
}

export function MapPageView({ locale = "en" }: { locale?: Locale }) {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  const siteCopy = getSiteCopy(locale);

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight">
          {siteCopy.map.heading}
        </h1>
        <p className="max-w-2xl text-sm text-[var(--ink-muted)]">
          {siteCopy.map.intro}
        </p>
      </section>

      <AmsterdamMapClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale={locale}
      />
    </div>
  );
}

export function AboutPageView({ locale = "en" }: { locale?: Locale }) {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  const siteCopy = getSiteCopy(locale);
  const ui = getUiCopy(locale);

  return (
    <div className="space-y-6">
      <section className="max-w-2xl space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">
          {siteCopy.about.heading}
        </h1>
        <p className="text-sm leading-relaxed text-[var(--ink-primary)]">
          {siteCopy.about.lead}
        </p>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          {siteCopy.about.system}
        </p>
        <p className="text-sm">
          <a
            href={siteCopy.about.storyUrl}
            className="underline underline-offset-4 hover:text-[var(--ink-muted)]"
          >
            {siteCopy.about.storyLink}
          </a>
        </p>
        <div className="mono-meta flex flex-wrap items-center gap-4 pt-1 text-xs text-[var(--ink-muted)]">
          <a
            href={siteCopy.authorUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {siteCopy.authorName}
          </a>
          <a
            href={siteCopy.instagramUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            Instagram ({siteCopy.instagramHandle})
          </a>
          <a
            href={siteCopy.repoUrl}
            className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
          >
            {ui.about.sourceOnGitHub}
          </a>
        </div>
      </section>

      <AboutStatsClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale={locale}
      />

      <PrintWaitlistForm mediaBaseUrl={mediaBaseUrl} locale={locale} />
    </div>
  );
}

export function PrintPageView({ locale = "en" }: { locale?: Locale }) {
  const taxonomy = loadTaxonomy();
  const mediaBaseUrl = process.env.NEXT_PUBLIC_MEDIA_BASE_URL || "/media";
  const siteCopy = getSiteCopy(locale);
  const ui = getUiCopy(locale);

  return (
    <div className="space-y-10">
      <section className="max-w-2xl space-y-2">
        <h1 className="text-2xl font-semibold tracking-tight sm:text-3xl">
          {ui.print.volumeHeading(siteCopy.siteName)}
        </h1>
        <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
          {ui.print.intro}
        </p>
        <div>
          <a href="#print" className="text-action inline-block">
            {ui.print.viewer.joinWaitlist}
          </a>
        </div>
      </section>

      <BookPreviewClient
        taxonomy={taxonomy}
        mediaBaseUrl={mediaBaseUrl}
        locale={locale}
      />

      <PrintWaitlistForm mediaBaseUrl={mediaBaseUrl} locale={locale} />

      <div className="mono-meta flex flex-wrap items-center gap-4 text-xs text-[var(--ink-muted)]">
        <Link
          href={localizePath("/", locale)}
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          {ui.print.browseArchive}
        </Link>
        <Link
          href={localizePath("/about", locale)}
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          {ui.print.aboutProject}
        </Link>
        <a
          href={siteCopy.instagramUrl}
          target="_blank"
          rel="noopener noreferrer"
          className="underline underline-offset-2 hover:text-[var(--ink-primary)]"
        >
          Instagram ({siteCopy.instagramHandle})
        </a>
      </div>
    </div>
  );
}
