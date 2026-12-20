#!/usr/bin/env bash
# 11-mutter-primary-gpu.sh — Paksa mutter memakai GPU NVIDIA diskret sebagai primary renderer.
#
# Masalah (laptop hybrid Intel + NVIDIA): mutter memilih iGPU (Intel) sebagai GPU utama
# karena ada panel internal, lalu menyalin setiap frame ke output yang digerakkan dGPU
# (mis. monitor eksternal 240Hz). Copy lintas-GPU itu membatasi frame rate (~65 fps di 240Hz).
# Dengan memberi tag udev "mutter-device-preferred-primary" ke DRM card NVIDIA, mutter
# merender di NVIDIA dan output-nya scanout langsung (240Hz penuh, panel internal tetap 144Hz).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"
require_non_root

RULE_FILE="/etc/udev/rules.d/61-mutter-preferred-primary.rules"

if [[ "${FORCE_MUTTER_PRIMARY:-0}" -ne 1 ]]; then
  if ! compgen -G "/usr/lib64/libmutter-*.so*" >/dev/null 2>&1; then
    warn "libmutter tidak ditemukan. Lewati step primary GPU (set FORCE_MUTTER_PRIMARY=1 untuk paksa)."
    exit 0
  fi
  if ! grep -qa "mutter-device-preferred-primary" /usr/lib64/libmutter-*.so* 2>/dev/null; then
    warn "Versi mutter ini tidak mendukung tag mutter-device-preferred-primary. Lewati (set FORCE_MUTTER_PRIMARY=1 untuk paksa)."
    exit 0
  fi
fi

NVIDIA_CARD=""
for card in /sys/class/drm/card[0-9]*; do
  [[ -e "$card/device/driver" ]] || continue
  if [[ "$(basename "$(readlink -f "$card/device/driver")")" == "nvidia" ]]; then
    NVIDIA_CARD="$card"
    break
  fi
done

if [[ -z "$NVIDIA_CARD" ]]; then
  warn "Tidak ada DRM card dengan driver nvidia (bukan laptop hybrid NVIDIA atau driver belum aktif). Lewati."
  exit 0
fi

VENDOR="$(cat "$NVIDIA_CARD/device/vendor")"
DEVICE="$(cat "$NVIDIA_CARD/device/device")"
RULE="SUBSYSTEM==\"drm\", DRIVERS==\"nvidia\", ATTRS{vendor}==\"$VENDOR\", ATTRS{device}==\"$DEVICE\", TAG+=\"mutter-device-preferred-primary\""

log "Primary GPU mutter -> NVIDIA ($(basename "$NVIDIA_CARD"), $VENDOR:$DEVICE)"

if [[ -f "$RULE_FILE" ]] && [[ "$(tr -d '\n' < "$RULE_FILE" | tr -s ' ')" == "$(printf '%s' "$RULE" | tr -s ' ')" ]]; then
  ok "Rule udev sudah terpasang & identik: $RULE_FILE"
else
  log "Tulis rule udev: $RULE_FILE"
  printf '%s\n' "$RULE" | sudo tee "$RULE_FILE" >/dev/null
  sudo udevadm control --reload
  sudo udevadm trigger --subsystem-match=drm
  ok "Rule udev ditulis dan di-reload."
fi

if udevadm info -q all -p "$NVIDIA_CARD" 2>/dev/null | grep -q 'TAGS=.*mutter-device-preferred-primary'; then
  ok "Tag aktif di $NVIDIA_CARD."
else
  warn "Tag belum terlihat di $NVIDIA_CARD (coba: sudo udevadm control --reload && sudo udevadm trigger --subsystem-match=drm)."
fi

warn "Logout lalu login (atau reboot) agar gnome-shell memilih NVIDIA sebagai primary GPU."
warn "Verifikasi: journalctl --user -b | grep 'selected primary' -> 'GPU /dev/dri/card0 selected primary given udev rule'"
