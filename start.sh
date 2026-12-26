#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] && (( PORT > 0 && PORT <= 65535 )) || { echo "PORT must be between 1 and 65535." >&2; exit 1; }
export PORT PROJECT_DIR

# Build package-based projects when present. Keep all generated output in PROJECT_DIR.
STATIC_DIR=""
if [[ -f package.json ]]; then
  if [[ -f package-lock.json ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  else
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
  /usr/bin/time -p npm run build --if-present
  for candidate in "$PROJECT_DIR/dist" "$PROJECT_DIR/build" "$PROJECT_DIR/out"; do
    if [[ -f "$candidate/index.html" ]]; then STATIC_DIR="$candidate"; break; fi
  done
  [[ -n "$STATIC_DIR" ]] || { echo "Build completed without dist/index.html, build/index.html, or out/index.html." >&2; exit 1; }
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR"
else
  # This repository currently has no app source. Generate a small static readiness page
  # as the build artifact so the preview remains useful and capture can verify rendering.
  /usr/bin/time -p mkdir -p "$PROJECT_DIR/dist"
  /usr/bin/time -p node - "$PROJECT_DIR/dist/index.html" <<'NODE'
const { writeFileSync } = require('node:fs')
const file = process.argv[2]
writeFileSync(file, `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#10131f">
  <title>PlayGround · Ready to play</title>
  <style>
    :root{color-scheme:dark;--ink:#f7f5ff;--muted:#a9abc0;--accent:#b9ff76;--violet:#a88bff}
    *{box-sizing:border-box}body{margin:0;min-height:100vh;background:radial-gradient(ellipse at 75% 15%,#352f61 0,transparent 36%),radial-gradient(ellipse at 5% 90%,#233d3b 0,transparent 32%),#10131f;color:var(--ink);font:16px/1.5 ui-sans-serif,system-ui,-apple-system,Segoe UI,sans-serif;display:grid;place-items:center;padding:24px}
    main{width:min(100%,920px);position:relative;overflow:hidden;border:1px solid #ffffff20;border-radius:32px;background:linear-gradient(145deg,#ffffff0d,#ffffff04);box-shadow:0 32px 100px #0007;padding:clamp(28px,7vw,72px)}
    .orb{position:absolute;width:230px;height:230px;border-radius:50%;right:-75px;top:-95px;background:linear-gradient(135deg,#bdff7880,#a88bff88);filter:blur(2px);opacity:.75}
    .brand{display:flex;align-items:center;gap:12px;color:var(--muted);font-size:.82rem;font-weight:750;letter-spacing:.16em;text-transform:uppercase}.mark{width:34px;height:34px;display:grid;place-items:center;border-radius:12px;background:var(--accent);color:#182014;font-size:19px;letter-spacing:0}
    h1{max-width:680px;margin:58px 0 16px;font-size:clamp(2.8rem,8vw,5.8rem);line-height:.98;letter-spacing:-.07em}h1 span{color:var(--accent)}p{max-width:560px;margin:0;color:var(--muted);font-size:clamp(1rem,2.4vw,1.18rem)}
    .status{display:inline-flex;align-items:center;gap:10px;margin-top:34px;padding:12px 16px;border:1px solid #b9ff7645;border-radius:999px;background:#b9ff7612;color:#d9ffbd;font-size:.92rem;font-weight:700}.dot{width:9px;height:9px;border-radius:50%;background:var(--accent);box-shadow:0 0 18px var(--accent)}
    footer{margin-top:58px;padding-top:20px;border-top:1px solid #ffffff18;color:#85889e;font-size:.82rem;display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap}
    @media(max-width:480px){body{padding:14px}main{border-radius:24px}.orb{width:155px;height:155px;right:-75px;top:-60px}h1{margin-top:50px}footer{margin-top:42px}}
    @media(prefers-reduced-motion:no-preference){.dot{animation:pulse 1.8s ease-in-out infinite}@keyframes pulse{50%{opacity:.55;transform:scale(.8)}}}
  </style>
</head>
<body><main><div class="orb" aria-hidden="true"></div><div class="brand"><span class="mark" aria-hidden="true">✦</span> PlayGround</div><h1>Your next<br><span>great thing.</span></h1><p>The preview is live and ready. This project has no app source yet, so this page is the lightweight static build placeholder.</p><div class="status" role="status"><span class="dot" aria-hidden="true"></span> Preview running</div><footer><span>Built as a self-contained static preview</span><span>Responsive · Accessible · Ready</span></footer></main></body>
</html>\n`)
NODE
  STATIC_DIR="$PROJECT_DIR/dist"
fi

# Publish deployment metadata for the preview controller, never inside the app output.
WEB_METADATA_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
/usr/bin/time -p mkdir -p "$WEB_METADATA_DIR"
/usr/bin/time -p node - "$PROJECT_DIR" "$STATIC_DIR" "$WEB_METADATA_DIR/deployment-output.json" <<'NODE'
const fs = require('node:fs')
const path = require('node:path')
const [project, directory, output] = process.argv.slice(2)
const root = path.resolve(project)
const built = path.resolve(directory)
if (built !== root && !built.startsWith(root + path.sep)) throw new Error('Static output must stay inside PROJECT_DIR.')
if (!fs.existsSync(path.join(built, 'index.html'))) throw new Error(`Missing ${path.join(built, 'index.html')}`)
fs.writeFileSync(output, JSON.stringify({ project: root, directory: built }))
NODE

export STATIC_DIR
# Serve the built static directory in the foreground; the controller owns this process.
/usr/bin/time -p node - "$STATIC_DIR" "$PORT" <<'NODE'
const fs = require('node:fs')
const path = require('node:path')
const http = require('node:http')
const root = path.resolve(process.argv[2])
const port = Number(process.argv[3])
const mime = { '.html':'text/html; charset=utf-8', '.css':'text/css; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.json':'application/json; charset=utf-8', '.svg':'image/svg+xml', '.png':'image/png', '.jpg':'image/jpeg', '.jpeg':'image/jpeg', '.webp':'image/webp', '.ico':'image/x-icon' }
const server = http.createServer((req, res) => {
  let pathname
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname) } catch { res.writeHead(400).end('Bad request'); return }
  let file = path.resolve(root, '.' + pathname)
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return }
  try {
    if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html')
    const body = fs.readFileSync(file)
    res.writeHead(200, { 'Content-Type': mime[path.extname(file).toLowerCase()] || 'application/octet-stream', 'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff' })
    if (req.method === 'HEAD') res.end(); else res.end(body)
  } catch { res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('Not found') }
})
server.listen(port, '0.0.0.0', () => console.log(`Serving ${root} on http://0.0.0.0:${port}`))
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)))
NODE
