"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
} from "react";
import { type WebBundle, WebBundleSchema } from "@/lib/schema";

interface LiveArchiveContextValue {
  bundle: WebBundle;
  isLoading: boolean;
  lastError: string | null;
  refresh: () => Promise<void>;
}

const LiveArchiveContext = createContext<LiveArchiveContextValue | null>(null);

const FOCUS_THROTTLE_MS = 3000;

export function LiveArchiveProvider({
  initialBundle,
  children,
}: {
  initialBundle: WebBundle;
  children: React.ReactNode;
}) {
  const [bundle, setBundle] = useState<WebBundle>(initialBundle);
  const [isLoading, setIsLoading] = useState<boolean>(false);
  const [lastError, setLastError] = useState<string | null>(null);
  const lastFetchedAtRef = useRef<number>(0);
  const inFlightRef = useRef<boolean>(false);

  const fetchLatest = useCallback(async (respectThrottle: boolean) => {
    const now = Date.now();
    if (respectThrottle && now - lastFetchedAtRef.current < FOCUS_THROTTLE_MS) {
      return;
    }
    if (inFlightRef.current) {
      return;
    }

    inFlightRef.current = true;
    setIsLoading(true);
    try {
      const res = await fetch("/api/specimens.json", {
        cache: "no-store",
        headers: {
          Accept: "application/json",
        },
      });
      if (!res.ok) {
        throw new Error(`HTTP ${res.status}`);
      }
      const raw = await res.json();
      const parsed = WebBundleSchema.parse(raw);
      lastFetchedAtRef.current = Date.now();
      setBundle(parsed);
      setLastError(null);
    } catch (err) {
      setLastError(err instanceof Error ? err.message : "Failed to load archive");
    } finally {
      inFlightRef.current = false;
      setIsLoading(false);
    }
  }, []);

  const refresh = useCallback(async () => {
    await fetchLatest(false);
  }, [fetchLatest]);

  useEffect(() => {
    void fetchLatest(false);

    const handleFocus = () => {
      void fetchLatest(true);
    };

    const handleVisibilityChange = () => {
      if (document.visibilityState === "visible") {
        void fetchLatest(true);
      }
    };

    window.addEventListener("focus", handleFocus);
    document.addEventListener("visibilitychange", handleVisibilityChange);
    return () => {
      window.removeEventListener("focus", handleFocus);
      document.removeEventListener("visibilitychange", handleVisibilityChange);
    };
  }, [fetchLatest]);

  return (
    <LiveArchiveContext.Provider
      value={{
        bundle,
        isLoading,
        lastError,
        refresh,
      }}
    >
      {children}
    </LiveArchiveContext.Provider>
  );
}

export function useLiveArchive(): LiveArchiveContextValue {
  const ctx = useContext(LiveArchiveContext);
  if (!ctx) {
    throw new Error("useLiveArchive must be used inside LiveArchiveProvider");
  }
  return ctx;
}
