#!/usr/bin/env bash
# Uninstall facetimehd-toggle files and GNOME Shell extension.
set -euo pipefail

TARGET_USER="${SUDO_USER:-}"
USER_EXPLICIT=0
EXT_UUID="facetimehd-toggle@tnorman42"

usage() {
  echo "Usage: sudo ./uninstall.sh [--user USERNAME]"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --user)
      [[ $# -ge 2 ]] || { echo "ERROR: --user requires a username" >&2; exit 2; }
      TARGET_USER="$2"
      USER_EXPLICIT=1
      shift 2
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

if [[ "${USER_EXPLICIT}" -eq 1 ]]; then
  if [[ -z "${TARGET_USER}" || "${TARGET_USER}" == "ALL" ]] \
    || ! [[ "${TARGET_USER}" =~ ^[a-z_][a-z0-9._-]*$ ]] \
    || ! id -- "${TARGET_USER}" >/dev/null 2>&1; then
    echo "ERROR: User '${TARGET_USER}' is invalid or does not exist." >&2
    exit 1
  fi
fi

rm -f \
  /etc/modprobe.d/facetimehd-off.conf \
  /etc/udev/rules.d/99-facetimehd-pm.rules \
  /etc/sudoers.d/99-facetimehd-toggle \
  /usr/local/sbin/facetimehd-ctl \
  /usr/local/bin/webcam \
  /usr/local/share/applications/facetimehd-toggle.desktop

udevadm control --reload-rules 2>/dev/null || true

if [[ -n "${TARGET_USER}" && "${TARGET_USER}" != "root" ]] && id -- "${TARGET_USER}" >/dev/null 2>&1; then
  target_uid="$(id -u -- "${TARGET_USER}")"
  target_home="$(getent passwd -- "${TARGET_USER}" | cut -d: -f6)"
  ext_dir="${target_home}/.local/share/gnome-shell/extensions/${EXT_UUID}"

  # Best-effort disable in the active desktop session before removing files
  if [[ -S "/run/user/${target_uid}/bus" ]] && command -v gnome-extensions >/dev/null 2>&1; then
    runuser -u "${TARGET_USER}" -- env \
      XDG_RUNTIME_DIR="/run/user/${target_uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${target_uid}/bus" \
      gnome-extensions disable "${EXT_UUID}" 2>/dev/null || true
  else
    echo "Note: Could not reach ${TARGET_USER}'s GNOME session bus; if the extension was enabled,"
    echo "run 'gnome-extensions disable ${EXT_UUID}' and log out/in to finish unloading it."
  fi

  if [[ -n "${target_home}" && -d "${ext_dir}" ]]; then
    rm -rf "${ext_dir}"
  fi
else
  echo "Warning: No non-root user detected (\$SUDO_USER unset/root); skipped GNOME extension removal." >&2
  echo "Re-run with '--user USERNAME' or manually remove ~/.local/share/gnome-shell/extensions/${EXT_UUID}." >&2
fi

echo "Removed facetimehd-toggle."
