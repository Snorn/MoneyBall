# MoneyBall — ASX Market Research Terminal

A single-page **ASX stock research terminal** with live data, styled as a *Minority Report*–inspired
holographic HUD: translucent glass panels, glowing cyan readouts, a boot-up sequence, scanlines,
projection flicker, and a targeting-reticle cursor.

It pulls **live ASX quotes from Yahoo Finance** — intraday and historical charts, fundamentals,
and a scrolling market tape — with no API key required.

> ⚠️ **Informational research tool only — NOT financial advice.** Data may be delayed or inaccurate.
> Nothing here is a recommendation to buy, sell, or hold any security. Do your own research and
> consult a licensed financial adviser.

---

## Features

- **Live ASX 200 index** + a scrolling tape of 16 major ASX stocks (click any to load it)
- **Equity monitor** — live price (AUD), day change, and fundamentals: Open, Prev Close,
  Day High/Low, Volume, 52-week High/Low
- **Interactive price chart** with a **1D / 5D / 1M / 1Y timeframe switcher** and a per-period
  change readout
- **Day-range & 52-week-range markers** showing where the price sits
- **Market state** (LIVE / LAST CLOSE) with exchange-time timestamp
- **Auto-refresh** (30s, toggleable), manual refresh, type-any-code lookup, and a session log
- **Runs anywhere** — a local PowerShell proxy for your PC, or a Cloudflare Worker when hosted;
  the app detects which to use automatically

---

## Why it needs a proxy

Yahoo Finance has excellent ASX coverage and needs no key, but it **doesn't send CORS headers**, so a
browser can't call it directly. A tiny proxy fetches Yahoo server-side and re-serves it with CORS.
Two interchangeable proxies are included:

| File | Use | Notes |
|---|---|---|
| [`server.ps1`](server.ps1) | Local (your PC) | Pure PowerShell, no installs, no key |
| [`worker.js`](worker.js) | Hosted (GitHub Pages, etc.) | Free Cloudflare Worker, edge-cached |

The app auto-detects its environment: relative `/api` on `localhost`, the Worker URL when hosted.

---

## Run it locally

**Requirements:** Windows with PowerShell (built in). No Python, Node, or installs needed.

1. Double-click **[`start.bat`](start.bat)** (or run
   `powershell -ExecutionPolicy Bypass -File server.ps1`).
2. It opens **http://localhost:8787** automatically.
3. Stop it with **Ctrl+C** in the console window.

> Open it via the server, not by double-clicking `index.html` — the page fetches from the local proxy.

---

## Host it on GitHub Pages (live data)

Deploy the free Cloudflare Worker, paste its URL into `index.html`, and publish.
Full click-by-click steps are in **[DEPLOY.md](DEPLOY.md)**.

---

## Project structure

```
your-repo/
├─ .github/workflows/
│  └─ pages.yml    # GitHub Actions: auto-publishes stock-oracle/ to Pages
└─ stock-oracle/
   ├─ index.html   # the entire UI + logic (single file)
   ├─ server.ps1   # local data proxy (PowerShell)
   ├─ start.bat    # one-click launcher for the local proxy
   ├─ worker.js    # Cloudflare Worker data proxy (for hosting)
   ├─ DEPLOY.md    # GitHub Pages + Cloudflare Worker deployment guide
   ├─ .gitignore
   └─ README.md    # this file
```

## Tech notes

- **No framework, no build step** — one HTML file with vanilla JS and Canvas.
- **Data:** Yahoo Finance `v8/finance/chart` endpoint (`.AX` symbols; `^AXJO` for the ASX 200).
- **Caching:** both proxies cache upstream responses briefly to avoid hammering Yahoo.

## Credits

Data provided by Yahoo Finance. This project is not affiliated with, endorsed by, or connected to
Yahoo, the ASX, or any listed company.
