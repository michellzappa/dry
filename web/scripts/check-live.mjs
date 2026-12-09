const origin = (process.env.SITE_URL || "https://dry.michellzappa.com").replace(/\/+$/, "");
const publishToken = (process.env.DRY_PUBLISH_TOKEN || "").trim();

const MAX_ATTEMPTS = 6;
const RETRY_DELAY_MS = 10_000;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function stripTags(html) {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function assert(cond, msg) {
  if (!cond) {
    throw new Error(msg);
  }
}

async function fetchWithTimeout(url, options = {}) {
  return fetch(url, {
    ...options,
    signal: AbortSignal.timeout(15_000),
  });
}

async function runSingleCheckPass() {
  const failures = [];

  for (const route of ["/", "/map", "/about"]) {
    try {
      const res = await fetchWithTimeout(`${origin}${route}`);
      assert(res.status === 200, `${route}: expected 200, got ${res.status}`);
      assert(
        res.headers.get("x-content-type-options") === "nosniff",
        `${route}: missing X-Content-Type-Options: nosniff`
      );
      const vary = (res.headers.get("vary") || "").toLowerCase();
      assert(vary.includes("accept"), `${route}: missing Vary: Accept`);
      assert(!res.headers.get("cf-mitigated"), `${route}: received cf-mitigated challenge header`);

      const html = await res.text();
      const mainMatch = html.match(/<main[^>]*>([\s\S]*?)<\/main>/i);
      assert(mainMatch, `${route}: missing <main> in initial HTML`);
      const mainText = stripTags(mainMatch[1]);
      assert(!/[—–]/.test(mainText), `${route}: found em/en dash inside <main>`);
      if (route === "/") {
        assert(
          html.includes('data-domain="dry.michellzappa.com"'),
          "/: missing Plausible data-domain tag"
        );
        assert(html.includes('src="/api/script.js"'), "/: missing first-party Plausible script tag");
        assert(
          /<meta[^>]+name="color-scheme"[^>]+content="light dark"|<meta[^>]+content="light dark"[^>]+name="color-scheme"/i.test(
            html
          ),
          "/: missing color-scheme light dark meta tag"
        );
      }
    } catch (err) {
      failures.push(err instanceof Error ? err.message : String(err));
    }
  }

  try {
    const res = await fetchWithTimeout(`${origin}/api/script.js`);
    assert(res.status === 200, `/api/script.js: expected 200, got ${res.status}`);
    const ctype = (res.headers.get("content-type") || "").toLowerCase();
    assert(ctype.includes("javascript"), `/api/script.js: unexpected Content-Type ${ctype}`);
  } catch (err) {
    failures.push(err instanceof Error ? err.message : String(err));
  }

  try {
    const [negotiatedRes, directRes] = await Promise.all([
      fetchWithTimeout(`${origin}/`, { headers: { Accept: "text/markdown" } }),
      fetchWithTimeout(`${origin}/index.md`),
    ]);
    assert(negotiatedRes.status === 200, `Accept text/markdown /: expected 200, got ${negotiatedRes.status}`);
    assert(directRes.status === 200, `/index.md: expected 200, got ${directRes.status}`);
    const ctype = (negotiatedRes.headers.get("content-type") || "").toLowerCase();
    assert(ctype.includes("text/markdown"), `Accept text/markdown /: unexpected Content-Type ${ctype}`);
    const [negText, dirText] = await Promise.all([negotiatedRes.text(), directRes.text()]);
    assert(negText === dirText, `Negotiated / markdown differs from /index.md`);
  } catch (err) {
    failures.push(err instanceof Error ? err.message : String(err));
  }

  try {
    const res = await fetchWithTimeout(`${origin}/api/specimens.json`);
    assert(res.status === 200, `/api/specimens.json: expected 200, got ${res.status}`);
    const data = await res.json();
    assert(data.schemaVersion === 1, `/api/specimens.json: expected schemaVersion 1`);
    assert(Array.isArray(data.specimens), `/api/specimens.json: specimens is not an array`);
    assert(data.gpsPolicy !== "exact", `/api/specimens.json: gpsPolicy is exact; public coordinates must be coarsened`);
  } catch (err) {
    failures.push(err instanceof Error ? err.message : String(err));
  }

  for (const path of ["/robots.txt", "/sitemap.xml", "/feed.xml", "/llms.txt", "/llms-full.txt"]) {
    try {
      const res = await fetchWithTimeout(`${origin}${path}`);
      assert(res.status === 200, `${path}: expected 200, got ${res.status}`);
    } catch (err) {
      failures.push(err instanceof Error ? err.message : String(err));
    }
  }

  try {
    const res = await fetchWithTimeout(`${origin}/specimen/nonexistent-9999`);
    assert(res.status === 404, `/specimen/nonexistent-9999: expected 404, got ${res.status}`);
  } catch (err) {
    failures.push(err instanceof Error ? err.message : String(err));
  }

  try {
    const res = await fetchWithTimeout(`${origin}/api/publish/manifest`, {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: "{}",
    });
    assert(
      res.status === 401,
      `Unauthenticated PUT /api/publish/manifest: expected 401, got ${res.status}`
    );
  } catch (err) {
    failures.push(err instanceof Error ? err.message : String(err));
  }

  if (publishToken.length > 0) {
    try {
      const res = await fetchWithTimeout(`${origin}/api/publish/status`, {
        headers: { Authorization: `Bearer ${publishToken}` },
      });
      assert(res.status === 200, `Authenticated GET /api/publish/status: expected 200, got ${res.status}`);
      const payload = await res.json();
      assert(payload.ok === true, `Authenticated GET /api/publish/status: expected ok === true`);
    } catch (err) {
      failures.push(err instanceof Error ? err.message : String(err));
    }
  }

  return failures;
}

for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt += 1) {
  const failures = await runSingleCheckPass();
  if (failures.length === 0) {
    console.log(
      `check:live ok (${origin}, auth check: ${publishToken.length > 0 ? "verified" : "skipped"})`
    );
    process.exit(0);
  }

  console.error(`Attempt ${attempt}/${MAX_ATTEMPTS} failures on ${origin}:`);
  for (const msg of failures) {
    console.error(`  - ${msg}`);
  }

  if (attempt < MAX_ATTEMPTS) {
    await sleep(RETRY_DELAY_MS);
  } else {
    process.exit(1);
  }
}
