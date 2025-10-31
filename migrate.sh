#!/usr/bin/env bash
set -Eeuo pipefail

# ==== Config (edit to fit your case) ====
SRC_USER_DATA="${SRC_USER_DATA:-$HOME/.config/google-chrome}"
SRC_PROFILE_DIR_ON_DISK="${SRC_PROFILE_DIR_ON_DISK:-Pro}"    # e.g. Default / "Profile 1" / Pro
DST_USER_DATA="${DST_USER_DATA:-$HOME/.local/share/remote-chrome-pro}"

# ==== Preflight ====
if pgrep -a chrome | grep -q "$SRC_USER_DATA"; then
  echo "ERROR: Chrome seems running with $SRC_USER_DATA. Please close all Chrome windows first."
  exit 1
fi

mkdir -p "$DST_USER_DATA"
echo "Source: $SRC_USER_DATA"
echo "Target: $DST_USER_DATA"

# ==== Copy root (Local State) + the profile dir ====
# Keep attributes; sparse files; faster copy with rsync.
rsync -aH --delete --info=progress2 \
  "$SRC_USER_DATA/Local State" \
  "$SRC_USER_DATA/$SRC_PROFILE_DIR_ON_DISK" \
  "$DST_USER_DATA/"

# ==== Optional: copy additional shared stores (favicons, extensions, policies) ====
for d in "First Run" "PNACL" "WidevineCdm" "GrShaderCache" "Safe Browsing" \
         "System Profile" "CertificateRevocation" "SSLErrorAssistant" \
         "Interventions" "Webstore Downloads" "Crashpad" "ShaderCache"; do
  [ -e "$SRC_USER_DATA/$d" ] && rsync -aH "$SRC_USER_DATA/$d" "$DST_USER_DATA/" || true
done

# ==== Remove locks to avoid 'profile in use' ====
#rm -f "$DST_USER_DATA"/Singleton* || true
#rm -f "$DST_USER_DATA/$SRC_PROFILE_DIR_ON_DISK/LOCK" || true

echo "Done. Target contains:"
du -sh "$DST_USER_DATA" || true

