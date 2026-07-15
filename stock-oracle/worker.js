// MoneyBall ASX Research Terminal - Cloudflare Worker data proxy
// Proxies live ASX quotes from Yahoo Finance (which has the data but sends no CORS
// headers) and re-serves them with CORS so a static site (e.g. GitHub Pages) can fetch.
// No API key required. Deploy this file as a Cloudflare Worker - see DEPLOY.md.
//
// Endpoints (mirror the local PowerShell server):
//   GET /api/chart?symbol=BHP.AX&range=1d&interval=5m
//   GET /api/tape?symbols=BHP.AX,CBA.AX,^AXJO

const YAHOO = "https://query1.finance.yahoo.com/v8/finance/chart/";
const UA = {
  "User-Agent":
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36",
};
// Locked to the site's own origin so only it can use this Worker from a browser.
// (Local dev uses the PowerShell proxy on localhost, not this Worker, so it's unaffected.)
// To allow more origins later (e.g. a custom domain), add them to this list.
const ALLOWED_ORIGINS = ["https://snorn.github.io"];
function corsHeaders(request) {
  const origin = request.headers.get("Origin");
  const allow = ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0];
  return {
    "Access-Control-Allow-Origin": allow,
    "Access-Control-Allow-Methods": "GET, OPTIONS",
    "Access-Control-Allow-Headers": "*",
    "Vary": "Origin",
  };
}

function json(body, status, cors) {
  return new Response(typeof body === "string" ? body : JSON.stringify(body), {
    status: status || 200,
    headers: { ...(cors || {}), "Content-Type": "application/json" },
  });
}

async function yahoo(symbol, range, interval, cacheTtl) {
  const url = `${YAHOO}${encodeURIComponent(symbol)}?range=${encodeURIComponent(range)}&interval=${encodeURIComponent(interval)}`;
  return fetch(url, { headers: UA, cf: { cacheTtl, cacheEverything: true } });
}

async function compactQuote(symbol) {
  try {
    const r = await yahoo(symbol, "1d", "1d", 30);
    const j = await r.json();
    const m = j.chart.result[0].meta;
    const price = m.regularMarketPrice;
    const prev = m.chartPreviousClose != null ? m.chartPreviousClose : m.previousClose;
    const chg = price != null && prev ? price - prev : null;
    const pct = chg != null && prev ? (chg / prev) * 100 : null;
    return { symbol, price, prevClose: prev, chg, pct, currency: m.currency };
  } catch (e) {
    return { symbol, error: true };
  }
}

// Tracked ASX universe for the movers board (40 symbols — under the 50-subrequest
// free-tier limit). Yahoo's market-wide screener needs authenticated crumbs, so we
// compute top movers across this liquid, keyless set instead.
const UNIVERSE = [
  "BHP","CBA","CSL","NAB","WBC","ANZ","WES","WOW","MQG","TLS",
  "FMG","RIO","WDS","GMG","TCL","STO","COL","QAN","ALL","REA",
  "XRO","JBH","ORG","SUN","QBE","RMD","S32","AMC","BXB","MIN",
  "PLS","NST","ASX","CPU","COH","FLT","WTC","SHL","SCG","IAG",
].map((c) => c + ".AX");

async function movers() {
  const quotes = await Promise.all(UNIVERSE.map(compactQuote));
  const valid = quotes.filter((q) => !q.error && q.pct != null && isFinite(q.pct));
  const gainers = [...valid].sort((a, b) => b.pct - a.pct).slice(0, 10);
  const losers = [...valid].sort((a, b) => a.pct - b.pct).slice(0, 10);
  return { universe: valid.length, asOf: Date.now(), gainers, losers };
}

export default {
  async fetch(request, env, ctx) {
    const cors = corsHeaders(request);
    if (request.method === "OPTIONS") return new Response(null, { headers: cors });

    const url = new URL(request.url);
    try {
      if (url.pathname === "/api/chart") {
        const symbol = url.searchParams.get("symbol") || "BHP.AX";
        const range = url.searchParams.get("range") || "1d";
        const interval = url.searchParams.get("interval") || "5m";
        const r = await yahoo(symbol, range, interval, 20);
        return json(await r.text(), r.status, cors);
      }

      if (url.pathname === "/api/tape") {
        const symbols = (url.searchParams.get("symbols") || "")
          .split(",")
          .map((s) => s.trim())
          .filter(Boolean)
          .slice(0, 40);
        const out = await Promise.all(symbols.map(compactQuote));
        return json(out, 200, cors);
      }

      if (url.pathname === "/api/movers") {
        // Cache the assembled board for 60s so repeat visitors don't re-fan-out to Yahoo.
        // (Cached CORS value is always the sole allowed origin, so serving the hit is safe.)
        const cache = caches.default;
        const key = new Request(new URL("/api/movers", url.origin).toString());
        const hit = await cache.match(key);
        if (hit) return hit;
        const data = await movers();
        const resp = new Response(JSON.stringify(data), {
          headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "max-age=60" },
        });
        if (ctx && ctx.waitUntil) ctx.waitUntil(cache.put(key, resp.clone()));
        return resp;
      }

      if (url.pathname === "/" || url.pathname === "") {
        return json({ ok: true, service: "moneyball-asx-proxy", endpoints: ["/api/chart", "/api/tape", "/api/movers"] }, 200, cors);
      }

      return json({ error: "not found" }, 404, cors);
    } catch (e) {
      return json({ error: String(e && e.message ? e.message : e) }, 502, cors);
    }
  },
};
