"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { DryBookCover } from "@/components/DryBookCover";
import { type Locale, getSiteCopy, getUiCopy, localizePath } from "@/lib/i18n";

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
export const WAITLIST_SUBSCRIBED_KEY = "dry-print-waitlist-subscribed";
export const WAITLIST_DISMISSED_KEY = "dry-print-waitlist-dismissed";
const WAITLIST_EVENT = "dry-waitlist-state-change";

export function readWaitlistState(): { subscribed: boolean; dismissed: boolean } {
  if (typeof window === "undefined") {
    return { subscribed: false, dismissed: false };
  }
  try {
    return {
      subscribed: window.localStorage.getItem(WAITLIST_SUBSCRIBED_KEY) === "1",
      dismissed: window.localStorage.getItem(WAITLIST_DISMISSED_KEY) === "1",
    };
  } catch {
    return { subscribed: false, dismissed: false };
  }
}

export function subscribeWaitlistState(onChange: () => void): () => void {
  if (typeof window === "undefined") return () => {};
  window.addEventListener(WAITLIST_EVENT, onChange);
  window.addEventListener("storage", onChange);
  return () => {
    window.removeEventListener(WAITLIST_EVENT, onChange);
    window.removeEventListener("storage", onChange);
  };
}

function broadcastWaitlistState() {
  if (typeof window !== "undefined") {
    window.dispatchEvent(new Event(WAITLIST_EVENT));
  }
}

interface PrintWaitlistFormProps {
  variant?: "section" | "inline";
  slotId?: string;
  mediaBaseUrl?: string;
  locale?: Locale;
  onSuccess?: () => void;
  onDismiss?: () => void;
}

export function PrintWaitlistForm({
  variant = "section",
  slotId = "about",
  mediaBaseUrl = "/media",
  locale = "en",
  onSuccess,
  onDismiss,
}: PrintWaitlistFormProps) {
  const siteCopy = getSiteCopy(locale);
  const ui = getUiCopy(locale);
  const copy = siteCopy.printWaitlist;
  const [email, setEmail] = useState("");
  const [company, setCompany] = useState("");
  const [status, setStatus] = useState<"idle" | "submitting" | "success" | "error">("idle");
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    if (variant === "section" && readWaitlistState().subscribed) {
      setStatus("success");
      setMessage(copy.success);
    }
  }, [variant, copy.success]);

  async function handleSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const trimmed = email.trim();
    if (!EMAIL_RE.test(trimmed)) {
      setStatus("error");
      setMessage(copy.invalidEmail);
      return;
    }

    setStatus("submitting");
    setMessage(null);

    try {
      const res = await fetch("/api/waitlist", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: trimmed, company, slot: slotId }),
      });

      if (res.ok) {
        setStatus("success");
        setMessage(copy.success);
        setEmail("");
        try {
          window.localStorage.setItem(WAITLIST_SUBSCRIBED_KEY, "1");
        } catch {
          // Ignore storage errors.
        }
        onSuccess?.();
        broadcastWaitlistState();
        return;
      }

      if (res.status === 400) {
        setStatus("error");
        setMessage(copy.invalidEmail);
        return;
      }

      setStatus("error");
      setMessage(copy.error);
    } catch {
      setStatus("error");
      setMessage(copy.error);
    }
  }

  function handleDismiss() {
    try {
      window.localStorage.setItem(WAITLIST_DISMISSED_KEY, "1");
    } catch {
      // Ignore storage errors.
    }
    broadcastWaitlistState();
    onDismiss?.();
  }

  const emailInputId = `print-waitlist-email-${slotId}`;
  const companyInputId = `print-waitlist-company-${slotId}`;

  if (variant === "inline") {
    return (
      <aside
        aria-label={copy.heading}
        className="col-span-full my-3 border border-[var(--line-hairline)] bg-[var(--bg-surface)] px-5 py-6 sm:px-7 sm:py-7"
      >
        <div className="flex flex-col gap-6 lg:flex-row lg:items-center lg:justify-between lg:gap-8">
          <div className="flex flex-col gap-5 sm:flex-row sm:items-center sm:gap-6">
            <Link
              href={localizePath("/print", locale)}
              aria-label={ui.print.volumeHeading(siteCopy.siteName)}
              className="shrink-0 transition-opacity hover:opacity-90"
            >
              <DryBookCover size="md" mediaBaseUrl={mediaBaseUrl} />
            </Link>
            <div className="max-w-md space-y-1.5">
              <p className="meta-label">{copy.heading}</p>
              <p className="text-base font-medium tracking-tight text-[var(--ink-primary)]">
                <Link
                  href={localizePath("/print", locale)}
                  className="hover:underline underline-offset-4"
                >
                  {ui.print.volumeHeading(siteCopy.siteName)}
                </Link>
              </p>
              <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
                {copy.body}
              </p>
              <Link
                href={localizePath("/print", locale)}
                className="text-action inline-block pt-1"
              >
                {locale === "nl" ? "Blader door het boek" : "Preview the book"}
              </Link>
            </div>
          </div>

          {status === "success" ? (
            <p role="status" className="mono-meta text-xs text-[var(--ink-primary)]">
              {message}
            </p>
          ) : (
            <div className="flex flex-col gap-2 lg:min-w-[340px]">
              <form
                onSubmit={handleSubmit}
                noValidate
                className="flex flex-col gap-3 sm:flex-row sm:items-end"
              >
                <div className="index-field flex-1">
                  <label htmlFor={emailInputId} className="index-label">
                    {copy.emailLabel}
                  </label>
                  <input
                    id={emailInputId}
                    name="email"
                    type="email"
                    autoComplete="email"
                    inputMode="email"
                    required
                    placeholder={copy.placeholder}
                    value={email}
                    onChange={(e) => {
                      setEmail(e.target.value);
                      if (status !== "idle") {
                        setStatus("idle");
                        setMessage(null);
                      }
                    }}
                    disabled={status === "submitting"}
                    className="index-input"
                  />
                </div>

                <div aria-hidden="true" className="hidden">
                  <label htmlFor={companyInputId}>Company</label>
                  <input
                    id={companyInputId}
                    name="company"
                    type="text"
                    tabIndex={-1}
                    autoComplete="off"
                    value={company}
                    onChange={(e) => setCompany(e.target.value)}
                  />
                </div>

                <div className="flex items-center gap-3 self-start sm:self-end">
                  <button
                    type="submit"
                    disabled={status === "submitting"}
                    className="action shrink-0"
                  >
                    {status === "submitting" ? copy.submitting : copy.submit}
                  </button>
                  <button
                    type="button"
                    onClick={handleDismiss}
                    className="text-action shrink-0"
                  >
                    {ui.print.hide}
                  </button>
                </div>
              </form>

              {message && (
                <p role="alert" className="mono-meta text-xs text-[var(--ink-muted)]">
                  {message}
                </p>
              )}
            </div>
          )}
        </div>
      </aside>
    );
  }

  return (
    <section
      id="print"
      aria-labelledby="print-edition-heading"
      className="max-w-2xl border border-[var(--line-hairline)] bg-[var(--bg-surface)] p-6 sm:p-8"
    >
      <div className="flex flex-col gap-6 sm:flex-row sm:items-center sm:gap-8">
        <DryBookCover size="md" mediaBaseUrl={mediaBaseUrl} />
        <div className="min-w-0 flex-1 space-y-3">
          <h2 id="print-edition-heading" className="section-title">
            {copy.heading}
          </h2>
          <p className="text-sm leading-relaxed text-[var(--ink-muted)]">
            {copy.body}
          </p>

      <form
        onSubmit={handleSubmit}
        noValidate
        className="flex flex-col gap-3 pt-1 sm:flex-row sm:items-end"
      >
        <div className="index-field flex-1">
          <label htmlFor={emailInputId} className="index-label">
            {copy.emailLabel}
          </label>
          <input
            id={emailInputId}
            name="email"
            type="email"
            autoComplete="email"
            inputMode="email"
            required
            placeholder={copy.placeholder}
            value={email}
            onChange={(e) => {
              setEmail(e.target.value);
              if (status !== "idle") {
                setStatus("idle");
                setMessage(null);
              }
            }}
            disabled={status === "submitting"}
            className="index-input"
          />
        </div>

        {/* Honeypot field for bot filtering without CAPTCHA */}
        <div aria-hidden="true" className="hidden">
          <label htmlFor={companyInputId}>Company</label>
          <input
            id={companyInputId}
            name="company"
            type="text"
            tabIndex={-1}
            autoComplete="off"
            value={company}
            onChange={(e) => setCompany(e.target.value)}
          />
        </div>

        <button
          type="submit"
          disabled={status === "submitting"}
          className="action shrink-0 self-start sm:self-end"
        >
          {status === "submitting" ? copy.submitting : copy.submit}
        </button>
      </form>

      {message && (
        <p
          role={status === "error" ? "alert" : "status"}
          className={`mono-meta text-xs ${
            status === "success"
              ? "text-[var(--ink-primary)]"
              : "text-[var(--ink-muted)]"
          }`}
        >
          {message}
        </p>
      )}
        </div>
      </div>
    </section>
  );
}
