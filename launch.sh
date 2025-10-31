#!/usr/bin/env bash
set -Eeuo pipefail

# ===== Config (env-overridable) =====
#RES="${RES:-1280x800}"
RES="${RES:-600x1335}"
DEPTH="${DEPTH:-24}"
VNC_PORT="${VNC_PORT:-5901}"
NOVNC_PORT="${NOVNC_PORT:-6081}"
URL="${URL:-https://example.com}"
PROFILE_DIR_ON_DISK="${PROFILE_DIR_ON_DISK:-Pro}"
USER_DATA_DIR="${USER_DATA_DIR:-$HOME/.local/share/remote-chrome-pro}"
PASSWORD_STORE="${PASSWORD_STORE:-auto}"   # auto|gnome|kwallet5|basic
NOVNC_BIND_HOST="${NOVNC_BIND_HOST:-127.0.0.1}"

# ===== Functions =====
pick_display() { local n=95; while [[ -e "/tmp/.X11-unix/X$n" ]]; do n=$((n+1)); done; echo ":$n"; }

start_keyring_if_needed() {
  # Start a DBus session if we are not under one; required by keyring/kwallet.
  if ! env | grep -q ^DBUS_SESSION_BUS_ADDRESS=; then
    eval "$(dbus-launch --sh-syntax)"
    export DBUS_SESSION_BUS_ADDRESS
  fi

  case "$PASSWORD_STORE" in
    gnome)
      # Start gnome-keyring for 'secrets' component only.
      # You'll be prompted to unlock the keyring on first use if it is locked.
      eval "$(/usr/bin/gnome-keyring-daemon --start --components=secrets 2>/dev/null || true)"
      export $(/usr/bin/gnome-keyring-daemon --components=secrets --start 2>/dev/null | sed 's/;.*$//') || true
      ;;
    kwallet5)
      # Ensure kwallet is DBus-activatable; sometimes just exporting KDE vars helps.
      export KDE_SESSION_VERSION=5
      # kwalletd5 is typically auto-started on demand via DBus; nothing else required.
      ;;
    basic|auto)
      # 'basic' stores new secrets without external keyring. If your original profile used a keyring,
      # cookies/passwords might still need that keyring to decrypt. Prefer matching the original backend.
      ;;
  esac
}

# ===== Preflight =====
for cmd in Xvfb x11vnc websockify openbox google-chrome-stable; do
  command -v "$cmd" >/dev/null || { echo "Missing: $cmd"; exit 1; }
done
[ -f "$HOME/.vnc/passwd" ] || { echo "Run: x11vnc -storepasswd"; exit 1; }
[ -d "$USER_DATA_DIR/$PROFILE_DIR_ON_DISK" ] || { echo "Profile dir not found: $USER_DATA_DIR/$PROFILE_DIR_ON_DISK"; exit 1; }
[[ $(google-chrome-stable --version) ]] || { echo "Chrome not installed?"; exit 1; }

# Guard: do not share the same user-data-dir concurrently.
if pgrep -a chrome | grep -q -- "--user-data-dir=${USER_DATA_DIR}"; then
  echo "Refusing to start: $USER_DATA_DIR is in use by another Chrome process."; exit 1
fi

DISP="${DISP:-$(pick_display)}"
WORKDIR="$(mktemp -d -t xvfb-auth-XXXX)"
XAUTH="$WORKDIR/.Xauthority"
COOKIE="$(mcookie)"
xauth -f "$XAUTH" add "$DISP" . "$COOKIE"
trap 'pkill -P $$ >/dev/null 2>&1 || true; rm -rf "$WORKDIR"' EXIT

# ===== Start Xvfb + WM =====
Xvfb "$DISP" -screen 0 "${RES}x${DEPTH}" -nolisten tcp -auth "$XAUTH" &
sleep 1
DISPLAY="$DISP" XAUTHORITY="$XAUTH" openbox >/dev/null 2>&1 &

# ===== Start keyring backend if requested =====
start_keyring_if_needed

# Map PASSWORD_STORE to chrome flags.
case "$PASSWORD_STORE" in
  gnome)   PS_FLAG="--password-store=gnome";;
  kwallet5)PS_FLAG="--password-store=kwallet5";;
  basic)   PS_FLAG="--password-store=basic";;
  auto|*)  PS_FLAG="";;  # Let Chrome decide (tries keyring first)
esac

# ===== Launch Chrome in the virtual display =====
DISPLAY="$DISP" XAUTHORITY="$XAUTH" google-chrome-stable \
  --user-data-dir="$USER_DATA_DIR" \
  --profile-directory="$PROFILE_DIR_ON_DISK" \
  $PS_FLAG \
  --no-first-run --no-default-browser-check \
  --ozone-platform=x11 \
  "$URL" &

# ===== Expose via VNC/noVNC =====
#x11vnc -display "$DISP" -auth "$XAUTH" -rfbport "$VNC_PORT" \
#  -rfbauth "$HOME/.vnc/passwd" -localhost \
#  -forever -shared -noxdamage -repeat -xkb \
#  2>&1 &
  #-encodings "tight zrle hextile raw" -nojpeg -compresslevel 1 \

DISPLAY="$DISP" XAUTHORITY="$XAUTH" \
x0vncserver \
  -rfbport "$VNC_PORT" \
  -PasswordFile "$HOME/.vnc/passwd" \
  -AlwaysShared=1 \
  2>&1 &

  #-localhost \


echo "Open noVNC at: http://${NOVNC_BIND_HOST}:${NOVNC_PORT}/vnc.html"
websockify "${NOVNC_BIND_HOST}:$NOVNC_PORT" "localhost:$VNC_PORT" --web=/usr/share/webapps/novnc
