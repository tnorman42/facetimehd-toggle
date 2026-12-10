#!/usr/bin/env bash
# Install facetimehd-toggle (blacklist, boot runtime-PM udev rule, root helper,
# validated sudoers rule, CLI, desktop entry, and optional GNOME Shell extension).
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${SUDO_USER:-}"
INSTALL_GNOME=1
EXT_UUID="facetimehd-toggle@tnorman42"

usage() {
  cat <<'EOF'
Usage: sudo ./install.sh [--user USERNAME] [--no-gnome]

Options:
  --user USERNAME  Non-root user granted passwordless access to facetimehd-ctl
                   and where the GNOME extension is installed (default: $SUDO_USER).
  --no-gnome       Skip installing the GNOME Shell extension.
  -h, --help       Show this help message and exit.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --user)
      [[ $# -ge 2 ]] || { echo "ERROR: --user requires a username" >&2; exit 2; }
      TARGET_USER="$2"
      shift 2
      ;;
    --no-gnome)
      INSTALL_GNOME=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root: sudo $0" >&2
  exit 1
fi

if [[ -z "${TARGET_USER}" || "${TARGET_USER}" == "ALL" ]] \
  || ! [[ "${TARGET_USER}" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
  echo "ERROR: Invalid or missing non-root username '${TARGET_USER}'. Pass --user USERNAME." >&2
  exit 1
fi

if ! id -- "${TARGET_USER}" >/dev/null 2>&1; then
  echo "ERROR: User '${TARGET_USER}' does not exist." >&2
  exit 1
fi

if [[ "$(id -u -- "${TARGET_USER}")" -eq 0 ]]; then
  echo "ERROR: Target user '${TARGET_USER}' has UID 0; pass a non-root user via --user." >&2
  exit 1
fi

TARGET_HOME="$(getent passwd -- "${TARGET_USER}" | cut -d: -f6)"
TARGET_GROUP="$(id -gn -- "${TARGET_USER}")"

echo "==> 1. Installing modprobe blacklist & boot PCIe runtime PM rule..."
install -Dm644 -o root -g root "${SCRIPT_DIR}/config/modprobe-facetimehd-off.conf" \
  /etc/modprobe.d/facetimehd-off.conf
install -Dm644 -o root -g root "${SCRIPT_DIR}/config/udev-99-facetimehd-pm.rules" \
  /etc/udev/rules.d/99-facetimehd-pm.rules
udevadm control --reload-rules 2>/dev/null || true

echo "==> 2. Installing facetimehd-ctl helper, webcam CLI, and desktop entry..."
install -Dm755 -o root -g root "${SCRIPT_DIR}/bin/facetimehd-ctl" \
  /usr/local/sbin/facetimehd-ctl
install -Dm755 -o root -g root "${SCRIPT_DIR}/bin/webcam" \
  /usr/local/bin/webcam
install -Dm644 -o root -g root "${SCRIPT_DIR}/config/facetimehd-toggle.desktop" \
  /usr/local/share/applications/facetimehd-toggle.desktop

echo "==> 3. Installing scoped sudoers rule for '${TARGET_USER}'..."
tmp_sudoers="$(mktemp)"
trap 'rm -f "${tmp_sudoers}"' EXIT
cat > "${tmp_sudoers}" <<EOF
# /etc/sudoers.d/99-facetimehd-toggle
# Allow ${TARGET_USER} to toggle the FaceTime HD kernel module on/off without a password.
${TARGET_USER} ALL=(root) NOPASSWD: /usr/local/sbin/facetimehd-ctl on, /usr/local/sbin/facetimehd-ctl off, /usr/local/sbin/facetimehd-ctl status
EOF
chmod 0440 "${tmp_sudoers}"
visudo -cf "${tmp_sudoers}"
install -Dm440 -o root -g root "${tmp_sudoers}" /etc/sudoers.d/99-facetimehd-toggle

if [[ "${INSTALL_GNOME}" -eq 1 ]]; then
  if [[ -n "${TARGET_HOME}" && -d "${TARGET_HOME}" ]]; then
    echo "==> 4. Installing GNOME Shell extension (${EXT_UUID})..."
    ext_dst="${TARGET_HOME}/.local/share/gnome-shell/extensions/${EXT_UUID}"
    # Create intermediate directories as TARGET_USER so ownership stays intact
    runuser -u "${TARGET_USER}" -- mkdir -p "${ext_dst}"
    install -Dm644 -o "${TARGET_USER}" -g "${TARGET_GROUP}" \
      "${SCRIPT_DIR}/gnome-extension/${EXT_UUID}/extension.js" "${ext_dst}/extension.js"
    install -Dm644 -o "${TARGET_USER}" -g "${TARGET_GROUP}" \
      "${SCRIPT_DIR}/gnome-extension/${EXT_UUID}/metadata.json" "${ext_dst}/metadata.json"
    install -Dm644 -o "${TARGET_USER}" -g "${TARGET_GROUP}" \
      "${SCRIPT_DIR}/gnome-extension/${EXT_UUID}/stylesheet.css" "${ext_dst}/stylesheet.css"
    echo "    Enable as ${TARGET_USER} after next GNOME login (or immediately if discovered):"
    echo "      gnome-extensions enable ${EXT_UUID}"
  else
    echo "  Warning: Home directory '${TARGET_HOME}' not found; skipping GNOME extension install." >&2
  fi
fi

echo "==> 5. Checking facetimehd kernel module..."
if ! modinfo facetimehd >/dev/null 2>&1; then
  echo "  Note: 'facetimehd' kernel module is not installed yet."
  echo "  Install patjak/facetimehd + patjak/facetimehd-firmware before running 'webcam on'."
else
  if /usr/local/sbin/facetimehd-ctl off >/dev/null 2>&1; then
    echo "  facetimehd module found; camera is currently OFF with PCIe runtime PM=auto."
  else
    echo "  Warning: facetimehd is currently in use and could not be unloaded right now." >&2
    echo "  Close any app using the camera and run 'webcam off' (or reboot)." >&2
  fi
fi

echo "==> Done! Use 'webcam on', 'webcam off', 'webcam toggle', or 'webcam status'."
