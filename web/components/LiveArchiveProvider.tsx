"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import { type WebBundle, WebBundleSchema } from "@/lib/schema";

interface LiveArchiveContextValue {
  bundle: WebBundle;
  isLoading: boolean;
  /** False while the static shell holds no plates and no live bundle has arrived yet. */
  ready: boolean;
  lastError: string | null;
  refresh: () => Promise<void>;
}

const LiveArchiveContext = createContext<LiveArchiveContextValue | null>(null);

const FOCUS_THROTTLE_MS = 3000;
const CACHE_KEY = "dry.live-archive.v1";

function readCachedBundle(): WebBundle | null {
  try {
    const raw = window.localStorage.getItem(CACHE_KEY);
    return raw ? WebBundleSchema.parse(JSON.parse(raw)) : null;
  } catch {
    return null;
  }
}

function writeCachedBundle(raw: unknown) {
  try {
    window.localStorage.setItem(CACHE_KEY, JSON.stringify(raw));
  } catch {
    // Storage full or blocked: the next visit waits for the network.
  }
}

export function LiveArchiveProvider({
  initialBundle,
  children,
}: {
  initialBundle: WebBundle;
  children: React.ReactNode;
}) {
  const [bundle, setBundle] = useState<WebBundle>(initialBundle);
  const [isLoading, setIsLoading] = useState<boolean>(false);
  const [ready, setReady] = useState<boolean>(initialBundle.specimens.length > 0);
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
      writeCachedBundle(raw);
      setBundle(parsed);
      setLastError(null);
    } catch (err) {
      setLastError(err instanceof Error ? err.message : "Failed to load archive");
    } finally {
      inFlightRef.current = false;
      setIsLoading(false);
      setReady(true);
    }
  }, []);

  const refresh = useCallback(async () => {
    await fetchLatest(false);
  }, [fetchLatest]);

  // The static shell ships an empty bundle. Swap in the cached live bundle
  // before first paint so the count and grid are right with no empty flash.
  useLayoutEffect(() => {
    if (initialBundle.specimens.length > 0) return;
    const cached = readCachedBundle();
    if (cached) {
      setBundle(cached);
      setReady(true);
    }
  }, [initialBundle]);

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
        ready,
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
