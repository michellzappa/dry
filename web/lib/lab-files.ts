/**
 * Lab files: full-size print files stored in R2 and shared with the lab by a
 * capability URL (dry.amsterdam/f/<token>/<file>). Studio uploads them in
 * parts, because a 4×4 print file is larger than one Worker request.
 */

export interface LabFile {
  token: string;
  filename: string;
  kind: "test" | "print";
  gridId: string | null;
  bytes: number;
  createdAt: string;
  url: string;
}

const PART_BYTES = 20 * 1024 * 1024;

async function postJson<T>(path: string, body: unknown): Promise<T> {
  const resp = await fetch(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const json = (await resp.json().catch(() => null)) as (T & { error?: string }) | null;
  if (!resp.ok || !json) throw new Error(json?.error || `HTTP ${resp.status}`);
  return json;
}

export async function fetchLabFiles(): Promise<LabFile[]> {
  const resp = await fetch("/api/print-files", { cache: "no-store" });
  if (!resp.ok) return [];
  const json = (await resp.json().catch(() => null)) as { files?: LabFile[] } | null;
  return Array.isArray(json?.files) ? json.files : [];
}

export async function uploadLabFile(
  blob: Blob,
  filename: string,
  meta: { kind: "test" | "print"; gridId?: string | null },
  onProgress?: (sent: number, total: number) => void
): Promise<LabFile> {
  const start = await postJson<{ token: string; filename: string; uploadId: string }>(
    "/api/print-files/start",
    { filename }
  );
  const parts: Array<{ partNumber: number; etag: string }> = [];
  for (let offset = 0, partNumber = 1; offset < blob.size; offset += PART_BYTES, partNumber += 1) {
    const params = new URLSearchParams({
      token: start.token,
      filename: start.filename,
      uploadId: start.uploadId,
      part: String(partNumber),
    });
    const resp = await fetch(`/api/print-files/part?${params}`, {
      method: "PUT",
      body: blob.slice(offset, offset + PART_BYTES),
    });
    const json = (await resp.json().catch(() => null)) as
      | { partNumber?: number; etag?: string; error?: string }
      | null;
    if (!resp.ok || !json?.etag) throw new Error(json?.error || `Part ${partNumber} failed`);
    parts.push({ partNumber, etag: json.etag });
    onProgress?.(Math.min(offset + PART_BYTES, blob.size), blob.size);
  }
  const done = await postJson<{ file: LabFile }>("/api/print-files/complete", {
    token: start.token,
    filename: start.filename,
    uploadId: start.uploadId,
    parts,
    kind: meta.kind,
    gridId: meta.gridId ?? null,
  });
  return done.file;
}

export function formatMegabytes(bytes: number): string {
  return `${Math.round(bytes / (1024 * 1024))} MB`;
}
