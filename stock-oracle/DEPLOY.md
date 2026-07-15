# Deploying MoneyBall to GitHub Pages (with live data)

GitHub Pages serves **static files only**, so it can't run `server.ps1`. And Yahoo Finance
blocks direct browser calls (no CORS headers). The fix: run the tiny proxy as a free
**Cloudflare Worker**, and point the hosted site at it.

The app auto-detects where it's running:

| Where it runs | Data source |
|---|---|
| `localhost` (your PC, via `start.bat`) | the local PowerShell proxy (`server.ps1`) |
| anywhere else (GitHub Pages) | the Cloudflare Worker (`worker.js`) |

You only need to do this once.

---

## Step 1 — Deploy the Worker (no CLI, no Node required)

1. Sign up free at **https://dash.cloudflare.com** (no credit card needed).
2. In the left sidebar: **Workers & Pages** → **Create** → **Create Worker**.
3. Give it a name, e.g. `moneyball-asx`, then **Deploy** (it deploys a placeholder).
4. Click **Edit code**. Delete the placeholder, then paste the **entire contents of `worker.js`**.
5. Click **Deploy** (top right).
6. Copy your Worker URL. It looks like:

   ```
   https://moneyball-asx.<your-subdomain>.workers.dev
   ```

7. Quick test — open this in your browser (should return JSON with a price):

   ```
   https://moneyball-asx.<your-subdomain>.workers.dev/api/chart?symbol=BHP.AX&range=1d&interval=5m
   ```

## Step 2 — Point the site at your Worker

Open `index.html`, find this line near the top of the `<script>`:

```js
const WORKER_BASE = "";  // e.g. "https://moneyball-asx.yourname.workers.dev"
```

Paste your Worker URL (no trailing slash):

```js
const WORKER_BASE = "https://moneyball-asx.your-subdomain.workers.dev";
```

## Step 3 — Publish to GitHub Pages

A GitHub Actions workflow is included at `.github/workflows/pages.yml`. It publishes the
`stock-oracle/` subfolder automatically, so you can push the whole project folder as-is
(no need to move files to the repo root).

1. Create a GitHub repo and push the project. The layout should look like:

   ```
   your-repo/
   ├─ .github/workflows/pages.yml
   └─ stock-oracle/
      ├─ index.html
      ├─ worker.js
      └─ ...
   ```

   `server.ps1` / `start.bat` are harmless to include — they're ignored when hosted.
2. In the repo: **Settings** → **Pages** → **Build and deployment** →
   **Source: GitHub Actions**. (You just select the source; the included workflow does the rest.)
3. Push to the `main` branch (or run the workflow manually from the **Actions** tab →
   *Deploy to GitHub Pages* → **Run workflow**).
4. When the workflow finishes (~1 min), open the URL it prints
   (`https://<you>.github.io/<repo>/`). Live ASX data should load.

> **Default branch not `main`?** Edit the `branches:` line in `.github/workflows/pages.yml`
> to match (e.g. `master`), or just trigger it manually via **Run workflow**.

---

## Notes

- **Cost:** Cloudflare's free tier is 100,000 requests/day — far more than this app uses.
- **Local dev still works:** run `start.bat` and open `http://localhost:8787` as before;
  it ignores `WORKER_BASE` and uses the local proxy.
- **Origin lock:** `worker.js` restricts browser access to the origins in its
  `ALLOWED_ORIGINS` list (currently `https://snorn.github.io`). To allow another
  origin later (e.g. a custom domain), add it to that array and redeploy the Worker.
- **Not financial advice:** unchanged — this remains an informational research tool.
