# Deskline

A clientless remote desktop for the browser. One Node process serves the client **and**
bridges a WebSocket to a VNC server, so the whole app is a single origin on a single
port — no reverse proxy, no tunnel, no plugin, nothing installed on the device you view
from.

```
browser ──HTTP──▶ server.js ──static files──▶ index.html
        ──WS────▶ /websockify ──TCP──▶ x11vnc:5900 ──▶ Xvfb :99 ──▶ xterm
```

## What is in this repo

| Path | What it is |
|---|---|
| `docs/` | the client page; GitHub Pages serves this folder |
| `server.js` | static file server + WebSocket→TCP bridge, one port |
| `windows/start-deskline.cmd` | double-click starter for a Windows PC: installs `ws`, starts the bridge, opens the page |
| `scripts/` | headless X desktop without root: package fetcher, Xvfb/xterm/x11vnc launcher, the `xkbcomp` shim |
| `package.json` | the one runtime dependency (`ws`) |

The noVNC bundle is not vendored here: the page imports `./vendor/novnc` when it exists and
otherwise falls back to a pinned jsDelivr copy (`@novnc/novnc@1.7.0`), so a page on a plain
file host can still load a client. If neither loads it says **Client missing**, which is a
bundle problem and is reported as one, not as a missing desktop.

## Two modes, one page

The page looks for a backend in this order, then connects with no further input:

1. **this origin** — a `HEAD /` carrying the bridge's `x-deskline` header, falling back to
   `GET /healthz` when a proxy strips the header. Serve the page from `server.js` on the PC
   and this is the only step: open `http://localhost:3011` and it connects by itself.
2. **an address saved once** — typed into "Connect to my PC", which stores it in that
   browser and retries it on every load. A `?host=<host[:port]>` link applies to that visit
   only, so a shared link cannot replace an address the visitor already saved.
3. **nothing** — static mode.

| Result | Mode | Behaviour |
|---|---|---|
| header or `200 ok` | **live** | imports noVNC, connects `ws(s)://<host>/websockify`, enables the tools |
| nothing answers | **static** | draws a sample session panel, disables the tools, offers the address field |
| backend answers, client will not load | **client missing** | says the bundle is the problem, not the desktop |

That is what makes the GitHub Pages copy honest: Pages serves the client but cannot run
the backend, so the page reports the mode instead of pretending. Same file, two hosts,
no separate branch to keep in sync by hand.

Development note: the saved-address path is tested by forcing the origin check to fail on a
page that can still reach a bridge, which exercises the same code. It has not been run
against a second physical host in this repo's testing.

## How it works

| Process | Role | Listens on |
|---|---|---|
| `Xvfb` | virtual X11 server holding a 1600×900×24 framebuffer | unix socket `:99` |
| `xterm` | the application drawing into that framebuffer | — |
| `x11vnc` | RFB 3.8 server, sends only damaged rectangles | `127.0.0.1:5900` |
| `server.js` | static files + WebSocket→TCP bridge | `0.0.0.0:3011` |
| noVNC 1.7 | client: decodes RFB to a canvas, sends input | your tab |

Protocol: `RFB 003.008` → security type 1 (None) → ServerInit → SetPixelFormat,
SetEncodings → a continuous loop of `FramebufferUpdateRequest` / `FramebufferUpdate`.
Pointer and key events travel back over the same socket, so a keypress is one RFB
message, not an HTTP round trip.

Browsers cannot open a raw TCP socket. `server.js` accepts the HTTP `Upgrade` on
`/websockify`, opens a TCP connection to port 5900, and pipes bytes both ways verbatim —
text frames are RFB data, not commands.

The VNC server has no password because it never leaves loopback: only `server.js` can
reach port 5900, and `server.js` is the process serving the page.

## Run it

```sh
# 1. a headless X desktop + RFB server on 127.0.0.1:5900 — no root, no apt
python3 scripts/fetch-debs.py xvfb x11vnc x11-xkb-utils xkb-data xterm x11-xserver-utils
gcc -shared -fPIC -O2 -o deps-root/lib/xkbshim.so scripts/xkbshim.c -ldl
./scripts/start-desktop.sh

# 2. the client + WebSocket bridge on one port
npm install
npm i @novnc/novnc && cp -r node_modules/@novnc/novnc docs/vendor/novnc
VNC_HOST=127.0.0.1 VNC_PORT=5900 PORT=3011 node server.js   # → http://localhost:3011
```

`xkbshim.so` exists because the X server shells out to a hardcoded `/usr/bin/xkbcomp`;
without root that path cannot be created, so the shim rewrites the command through
`LD_PRELOAD`.

`PORT`, `VNC_HOST` and `VNC_PORT` are the only knobs. `/healthz` answers `ok` while the
process is up; that single endpoint is what decides live vs. static.

## Point it at your own PC

**Windows, one step.** Install Node.js and a VNC server in service mode on `5900`, then
double-click [`windows/start-deskline.cmd`](windows/start-deskline.cmd): it installs the one
dependency, starts the bridge and opens <http://localhost:3011>, which finds the desktop
with nothing configured.

**Same origin is the automatic case.** Run `server.js` on the PC, open
`http://localhost:3011` there, and the page finds the desktop with nothing configured.
From a phone or another machine on the same network, `http://<pc-name>:3011` behaves the
same way — the page and the bridge are one origin, so the probe just succeeds.

**From a page hosted elsewhere, nothing is automatic, and that is a browser rule.** A page
cannot scan a LAN, and a home PC is behind NAT. What this page does instead is remember
one address: type it into "Connect to my PC" (saved in that browser and retried on every
load), or open a link with `?host=<host[:port]>`, which applies to that visit only so a
shared link cannot replace the address a visitor already saved. Two hard limits decide
whether that can work:

- **An HTTPS page can only reach HTTPS/WSS.** `http://192.168.1.20:3011` and `ws://` are
  blocked as mixed content, so the PC needs TLS in front of the bridge (reverse proxy or
  a tunnel that terminates HTTPS).
- **The address must be reachable from the browser.** `192.168.x.x` only resolves on that
  network; from outside, the PC needs a tunnel or a port forward.

A bare host gets `:3011` on an HTTP page and 443 on an HTTPS page.

Deskline speaks RFB, so it does not care what is behind the bridge.

- **Linux** — `x11vnc -display :0 -localhost -nopw -forever -shared`.
- **Windows** — TightVNC or UltraVNC bound to loopback, with `server.js` on the same
  machine so both ends are local:

  ```powershell
  npm install
  $env:VNC_PORT=5900; node server.js      # PowerShell
  set VNC_PORT=5900 && node server.js     # cmd.exe
  ```

  Then open <http://localhost:3011> — same origin, so it connects with nothing configured.
  Screen updates from a desktop compositor are much slower than a 4K60 game feed; for high
  frame rates Sunshine + Moonlight is the better tool. Deskline is the zero-install,
  any-browser path.

Keep the VNC server on `localhost` and let `server.js` be the only thing exposed. If you
must expose it directly, put a password and TLS in front of it — RFB sends credentials
weakly obfuscated, not encrypted.

## The published page

Published at <https://mccraekaiser48-cell.github.io/deskline/>.

`docs/` is served by GitHub Pages from `main`. The page is deliberately self-contained:
no sibling assets, no inlined binaries, and the noVNC bundle is only imported at runtime
by `connect()`, which the static build never calls. One text file that works on any
static host, including opening it from disk.

`docs/.nojekyll` stops Pages from running Jekyll over the output.

## Live demo

The live instance runs in a Linux sandbox (Xvfb + xterm + x11vnc + `server.js`). Its
preview URL is issued per session and bound to the host's own browser panel — request it
from anywhere else and you get `403 This preview is private`, even while the server is
healthy. That is a property of the preview host, not of this app, and it is the reason
the static Pages build exists as the shareable link.
