#!/usr/bin/env bash
# Start a headless X desktop (Xvfb + xterm) and expose it over VNC on 127.0.0.1:5900.
# No root: every binary and library comes from ./deps-root (see scripts/fetch-debs.py).
set -u
cd "$(dirname "$0")/.."
mkdir -p run logs

LIBDIRS="$PWD/deps-root/usr/lib/x86_64-linux-gnu:$PWD/deps-root/lib/x86_64-linux-gnu:$PWD/deps-root/usr/lib:$PWD/deps-root/lib:$PWD/deps-root/usr/lib/xorg"
export LD_LIBRARY_PATH="$LIBDIRS"
export PATH="$PWD/deps-root/usr/bin:$PWD/deps-root/usr/sbin:$PATH"
export XKB_CONFIG_ROOT="$PWD/deps-root/usr/share/X11/xkb"
export XLOCALEDIR="$PWD/deps-root/usr/share/X11/locale"
export FONTCONFIG_PATH="$PWD/deps-root/etc/fonts"
export DISPLAY=:99

# A minimal fontconfig setup so xterm can use the real DejaVu fonts instead of
# falling back to the built-in 6x13 bitmap font.
cat > /tmp/fonts.conf <<FC
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <dir>$PWD/deps-root/usr/share/fonts</dir>
  <cachedir>/tmp/fc-cache</cachedir>
</fontconfig>
FC
export FONTCONFIG_FILE=/tmp/fonts.conf

# The X server shells out to a hardcoded /usr/bin/xkbcomp. We have no root, so a
# tiny LD_PRELOAD shim rewrites that command to a wrapper we own (scripts/xkbshim.c).
export LD_PRELOAD="$PWD/deps-root/lib/xkbshim.so"
mkdir -p /tmp/xkb
cat > /tmp/xkb/xkbcomp <<SH
#!/bin/sh
ROOT="$PWD"
export LD_LIBRARY_PATH="$LIBDIRS"
export XKB_CONFIG_ROOT="\$ROOT/deps-root/usr/share/X11/xkb"
exec "\$ROOT/deps-root/usr/bin/xkbcomp" "\$@"
SH
chmod +x /tmp/xkb/xkbcomp

stop_one() {
  local f="run/$1.pid"
  if [ -f "$f" ]; then kill "$(cat "$f")" 2>/dev/null; rm -f "$f"; fi
}
for p in x11vnc xterm xvfb; do stop_one "$p"; done
sleep 0.4

setsid nohup deps-root/usr/bin/Xvfb :99 -screen 0 1600x900x24 -nolisten tcp -ac \
  -xkbdir "$PWD/deps-root/usr/share/X11/xkb" \
  > logs/xvfb.log 2>&1 &
echo $! > run/xvfb.pid
sleep 2
if ! kill -0 "$(cat run/xvfb.pid)" 2>/dev/null; then
  echo "FAIL: Xvfb did not stay up"; tail -5 logs/xvfb.log; exit 1
fi
grep -q 'Fatal server error' logs/xvfb.log && { echo "FAIL: see logs/xvfb.log"; exit 1; }
echo "xvfb up (pid $(cat run/xvfb.pid)) on :99"

deps-root/usr/bin/xsetroot -solid '#0A1424' 2>>logs/xvfb.log || echo "warn: xsetroot failed"

launch_term() {
  setsid nohup "$PWD/deps-root/usr/bin/xterm" "$@" \
    -bg '#0F1D33' -fg '#DCE7FF' -geometry 100x27+300+160 -b 2 -bd '#2F6BFF' \
    -xrm 'XTerm*highlightSelection: false' \
    -e "$PWD/scripts/motd.sh" > logs/xterm.log 2>&1 &
  echo $! > run/xterm.pid
  sleep 1.5
  kill -0 "$(cat run/xterm.pid)" 2>/dev/null
}

if launch_term -fa 'DejaVu Sans Mono' -fs 13; then
  echo "xterm up with DejaVu Sans Mono"
elif launch_term -fn fixed; then
  echo "xterm up with the built-in fixed font"
else
  echo "FAIL: xterm exited"; tail -5 logs/xterm.log; exit 1
fi

setsid nohup deps-root/usr/bin/x11vnc -display :99 -rfbport 5900 -localhost \
  -nopw -forever -shared -noxdamage -quiet -o logs/x11vnc.log \
  > logs/x11vnc.out 2>&1 &
echo $! > run/x11vnc.pid
sleep 2
if ! kill -0 "$(cat run/x11vnc.pid)" 2>/dev/null; then
  echo "FAIL: x11vnc exited"; tail -5 logs/x11vnc.log; exit 1
fi
echo "x11vnc up (pid $(cat run/x11vnc.pid)) on 127.0.0.1:5900"
