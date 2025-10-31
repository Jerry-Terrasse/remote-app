#!/usr/bin/env bash
set -Eeuo pipefail

# ---------- Config (env-overridable) ----------
#RES="${RES:-1200x2670}"
RES="${RES:-600x1335}"
DEPTH="${DEPTH:-24}"
VNC_PORT="${VNC_PORT:-5901}"
NOVNC_PORT="${NOVNC_PORT:-6081}"
NOVNC_BIND_HOST="${NOVNC_BIND_HOST:-127.0.0.1}"
URL="${URL:-https://google.com}"
PROFILE_NAME="${PROFILE_NAME:-Pro}"
USER_DATA_DIR="${USER_DATA_DIR:-$HOME/.local/share/remote-chrome-pro}"  # persistent

# ---------- Preflight checks ----------
MISSING=0
for cmd in Xvfb x11vnc websockify openbox google-chrome-stable; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing: $cmd"; MISSING=1
  fi
done
if [[ "$MISSING" -eq 1 ]]; then
  echo "Install with pacman/yay as shown in the README section above."; exit 1
fi
if [[ ! -f "$HOME/.vnc/passwd" ]]; then
  echo "Please run: x11vnc -storepasswd  (creates $HOME/.vnc/passwd)"; exit 1
fi

# Pick a free DISPLAY to avoid collision with your running Xorg/i3.
pick_display() { local n=95; while [[ -e "/tmp/.X11-unix/X$n" ]]; do n=$((n+1)); done; echo ":$n"; }
DISP="${DISP:-$(pick_display)}"

# Use per-session Xauthority (ephemeral cookie for least privilege).
WORKDIR="$(mktemp -d -t xvfb-auth-XXXX)"
XAUTH="$WORKDIR/.Xauthority"
COOKIE="$(mcookie)"
xauth -f "$XAUTH" add "$DISP" . "$COOKIE"

cleanup() { pkill -P $$ >/dev/null 2>&1 || true; rm -rf "$WORKDIR"; }
trap cleanup EXIT

# Hard guard: never share the same user-data-dir concurrently.
if pgrep -a chrome | grep -q -- "--user-data-dir=${USER_DATA_DIR}"; then
  echo "Refusing to start: USER_DATA_DIR appears in use by another Chrome process."; exit 1
fi

mkdir -p "$USER_DATA_DIR"

# ---------- Start virtual display & minimal WM ----------
Xvfb "$DISP" -screen 0 "${RES}x${DEPTH}" -nolisten tcp -auth "$XAUTH" &
sleep 1
DISPLAY="$DISP" XAUTHORITY="$XAUTH" openbox >/dev/null 2>&1 &

# ---------- Launch Chrome (persistent profile) ----------
# Important: --user-data-dir is persistent; --profile-directory selects a profile within it.
DISPLAY="$DISP" XAUTHORITY="$XAUTH" google-chrome-stable \
  --user-data-dir="$USER_DATA_DIR" \
  --profile-directory="$PROFILE_NAME" \
  --no-first-run --no-default-browser-check --password-store=basic \
  --ozone-platform=x11 \
  "$URL" &

# ---------- Expose via VNC and noVNC (localhost only; use SSH tunnel if remote) ----------
x11vnc -display "$DISP" -auth "$XAUTH" -rfbport "$VNC_PORT" \
  -rfbauth "$HOME/.vnc/passwd" -localhost \
  -forever -shared -noxdamage -repeat -xkb >/dev/null 2>&1 &

echo "Open noVNC at: http://${NOVNC_BIND_HOST}:${NOVNC_PORT}/vnc.html"
websockify "${NOVNC_BIND_HOST}:$NOVNC_PORT" "localhost:$VNC_PORT" --web=/usr/share/webapps/novnc
