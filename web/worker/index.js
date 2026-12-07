const SECURITY_HEADERS = [
  ["X-Content-Type-Options", "nosniff"],
  ["Referrer-Policy", "strict-origin-when-cross-origin"],
  ["X-Frame-Options", "DENY"],
];

function twinPathFor(pathname) {
  if (pathname === "/" || pathname === "") return "/index.md";
  const cleaned = pathname.replace(/\/+$/, "");
  if (cleaned === "/map" || cleaned === "/about") return `${cleaned}.md`;
  if (/^\/specimen\/[a-z0-9-]+$/.test(cleaned)) return `${cleaned}.md`;
  return null;
}

function wantsMarkdown(request) {
  const accept = request.headers.get("Accept") || "";
  return accept.includes("text/markdown");
}

function withHeaders(response, { isMarkdown = false, includeVaryAccept = false } = {}) {
  const res = new Response(response.body, response);
  for (const [key, value] of SECURITY_HEADERS) {
    res.headers.set(key, value);
  }
  if (includeVaryAccept) {
    res.headers.append("Vary", "Accept");
  }
  if (isMarkdown) {
    res.headers.set("Content-Type", "text/markdown; charset=utf-8");
    return res;
  }
  const contentType = res.headers.get("Content-Type") || "";
  if (/^text\/(html|plain)$/.test(contentType)) {
    res.headers.set("Content-Type", `${contentType}; charset=utf-8`);
  }
  return res;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const pathname = url.pathname;

    if (pathname.endsWith(".md")) {
      const mdRes = await env.ASSETS.fetch(request);
      if (mdRes.ok) {
        return withHeaders(mdRes, { isMarkdown: true, includeVaryAccept: true });
      }
      return withHeaders(mdRes);
    }

    const twinPath = twinPathFor(pathname);
    if (twinPath && wantsMarkdown(request)) {
      const twinUrl = new URL(twinPath, url);
      const twinRes = await env.ASSETS.fetch(new Request(twinUrl, request));
      if (twinRes.ok) {
        return withHeaders(twinRes, { isMarkdown: true, includeVaryAccept: true });
      }
    }

    const assetRes = await env.ASSETS.fetch(request);
    return withHeaders(assetRes, { includeVaryAccept: Boolean(twinPath) });
  },
};
