import Link from "next/link";

export default function NotFoundPage() {
  return (
    <div className="rounded-md border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-10 text-center">
      <h1 className="text-lg font-semibold">Page not found</h1>
      <p className="mt-2 text-sm text-[var(--ink-muted)]">
        The requested archive page does not exist.
      </p>
      <Link
        href="/"
        className="mt-4 inline-block rounded border border-[var(--line-hairline)] px-3 py-1.5 text-xs hover:border-[var(--ink-primary)]"
      >
        Back to archive
      </Link>
    </div>
  );
}
