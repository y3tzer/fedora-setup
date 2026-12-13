#!/usr/bin/env bash
set -euo pipefail

# Fedora Workstation Fast Network, DNF5 & Post-Install Setup
# Safe, idempotent, modular. Tested for Fedora 41+ (DNF5).

BOLD='\033[1m'
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
RESET='\033[0m'

log()  { printf "${CYAN}[setup]${RESET} %s\n" "$*"; }
ok()   { printf "${GREEN}[  ok ]${RESET} %s\n" "$*"; }
warn() { printf "${YELLOW}[warn ]${RESET} %s\n" "$*"; }
err()  { printf "${RED}[error]${RESET} %s\n" "$*" >&2; }

DO_NET=false
DO_DNF=false
DO_REPOS=false
DO_UPGRADE=false
DO_NVIDIA=false
DO_VM=false
DO_REMOTE=false
DO_TERMINAL=false
INTERACTIVE=true
REPOS_DONE=false

usage() {
  cat <<'EOF'
Usage: ./setup.sh [OPTIONS]

Run without options for interactive mode (applies network + DNF boost first,
then asks before each additional module).

Options:
  --fast        Network boost (TCP BBR) + DNF5 turbo + RPM Fusion + dnf upgrade
  --net         Only tune network (TCP BBR, fq, buffers, Wi-Fi powersave off, DNS fallback)
  --dnf         Only tune /etc/dnf/dnf.conf (12 parallel downloads, IPv4, fast mirror failover)
  --upgrade     Enable RPM Fusion + Flathub and run dnf upgrade --refresh
  --nvidia      Install NVIDIA drivers (akmod-nvidia + CUDA + VAAPI) & full codecs
  --vm          Install QEMU/KVM + virt-manager + OVMF + swtpm + USB redirect + virtio-win ISO
  --remote      Install Tailscale + enable OpenSSH server
  --terminal    Install yz-terminal (Zsh + Starship + animated yzfetch + yzls)
  --all         Run everything above in order
  -h, --help    Show this help
EOF
}

if [[ $# -gt 0 ]]; then
  INTERACTIVE=false
  for arg in "$@"; do
    case "$arg" in
      --fast)     DO_NET=true; DO_DNF=true; DO_REPOS=true; DO_UPGRADE=true ;;
      --net)      DO_NET=true ;;
      --dnf)      DO_DNF=true ;;
      --upgrade)  DO_REPOS=true; DO_UPGRADE=true ;;
      --nvidia)   DO_REPOS=true; DO_NVIDIA=true ;;
      --vm)       DO_VM=true ;;
      --remote)   DO_REMOTE=true ;;
      --terminal) DO_TERMINAL=true ;;
      --all)
        DO_NET=true; DO_DNF=true; DO_REPOS=true; DO_UPGRADE=true
        DO_NVIDIA=true; DO_VM=true; DO_REMOTE=true; DO_TERMINAL=true
        ;;
      -h|--help)  usage; exit 0 ;;
      *)          err "Unknown option: $arg"; usage; exit 1 ;;
    esac
  done
fi

if [[ ! -f /etc/fedora-release ]]; then
  err "This script is intended for Fedora Linux."
  exit 1
fi

FEDORA_VER="$(rpm -E %fedora)"
log "Detected $(cat /etc/fedora-release) (x86_64/F${FEDORA_VER})"

sudo -v

ask_yn() {
  local prompt="$1" default="${2:-y}" reply
  if [[ "$default" == "y" ]]; then
    read -r -p "${prompt} [Y/n] " reply || reply=""
    [[ -z "$reply" || "$reply" =~ ^[Yy]$ ]]
  else
    read -r -p "${prompt} [y/N] " reply || reply=""
    [[ "$reply" =~ ^[Yy]$ ]]
  fi
}

set_dnf_opt() {
  local key="$1" val="$2" file="/etc/dnf/dnf.conf"
  if sudo grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$file"; then
    sudo sed -i -E "s|^[[:space:]]*${key}[[:space:]]*=.*|${key}=${val}|" "$file"
  else
    printf '%s=%s\n' "$key" "$val" | sudo tee -a "$file" >/dev/null
  fi
}

step_net() {
  log "Tuning Linux network stack (TCP BBR + fq + high-throughput socket buffers)..."
  sudo tee /etc/sysctl.d/99-fast-network.conf >/dev/null <<'EOF'
# High-throughput TCP tuning (BBR + Fair Queueing)
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.netdev_max_backlog = 16384
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
EOF
  sudo sysctl --system >/dev/null

  sudo mkdir -p /etc/NetworkManager/conf.d
  sudo tee /etc/NetworkManager/conf.d/99-wifi-powersave-off.conf >/dev/null <<'EOF'
[connection]
wifi.powersave = 2
EOF

  sudo mkdir -p /etc/systemd/resolved.conf.d
  sudo tee /etc/systemd/resolved.conf.d/99-fast-dns.conf >/dev/null <<'EOF'
[Resolve]
FallbackDNS=1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4
Cache=yes
EOF
  sudo systemctl reload-or-restart systemd-resolved 2>/dev/null || true

  local cc
  cc="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo unknown)"
  ok "Network tuned (congestion control: ${cc}, DNS fallback: Cloudflare/Google)"
}

step_dnf() {
  log "Tuning /etc/dnf/dnf.conf for fast parallel downloads & mirror failover..."
  if [[ ! -f /etc/dnf/dnf.conf.bak ]]; then
    sudo cp /etc/dnf/dnf.conf /etc/dnf/dnf.conf.bak
  fi

  set_dnf_opt "max_parallel_downloads" "12"
  set_dnf_opt "defaultyes" "True"
  set_dnf_opt "timeout" "15"
  set_dnf_opt "minrate" "100k"
  set_dnf_opt "retries" "5"

  # Prefer IPv4 when IPv4 connectivity is healthy to avoid stalled ISP IPv6 mirrors
  if curl -4 -fsS --max-time 4 https://mirrors.fedoraproject.org >/dev/null 2>&1; then
    set_dnf_opt "ip_resolve" "4"
    ok "DNF5 tuned (12 parallel downloads, minrate=100k, timeout=15s, IPv4 preferred)"
  else
    ok "DNF5 tuned (12 parallel downloads, minrate=100k, timeout=15s)"
  fi
}

step_repos() {
  if [[ "$REPOS_DONE" == true ]]; then
    return 0
  fi
  log "Enabling RPM Fusion (Free & Nonfree) and Flathub..."
  sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm"

  if command -v flatpak >/dev/null 2>&1; then
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  fi
  REPOS_DONE=true
  ok "RPM Fusion + Flathub ready"
}

step_upgrade() {
  log "Running fast system upgrade (dnf upgrade --refresh)..."
  sudo dnf upgrade --refresh -y
  sudo dnf install -y git curl
  ok "System upgraded"
}

step_nvidia() {
  log "Installing NVIDIA drivers (akmod-nvidia + CUDA + VAAPI) & multimedia codecs..."
  sudo dnf install -y \
    akmod-nvidia \
    xorg-x11-drv-nvidia-cuda
  sudo dnf install -y --skip-unavailable \
    libva-nvidia-driver \
    libva-utils || true

  log "Swapping to full ffmpeg & GStreamer codecs..."
  sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing || true
  sudo dnf install -y --skip-unavailable \
    gstreamer1-plugins-bad-freeworld \
    gstreamer1-plugins-ugly \
    gstreamer1-plugin-openh264 || true

  log "Waiting for NVIDIA kernel module (akmods) to finish compiling..."
  sudo akmods --force || true
  for _ in $(seq 1 36); do
    if modinfo -F version nvidia >/dev/null 2>&1; then
      ok "NVIDIA module built: $(modinfo -F version nvidia)"
      return 0
    fi
    sleep 5
  done
  warn "NVIDIA module is still building in the background. Wait until 'modinfo -F version nvidia' prints a version before rebooting."
}

step_vm() {
  log "Installing QEMU/KVM + virt-manager + UEFI/TPM + SPICE USB redirection..."
  sudo dnf install -y --skip-unavailable \
    qemu-kvm \
    libvirt \
    virt-install \
    virt-manager \
    virt-viewer \
    edk2-ovmf \
    swtpm \
    swtpm-tools \
    usbredir \
    spice-gtk-tools \
    libvirt-daemon-config-network \
    libvirt-daemon-kvm

  sudo systemctl enable --now libvirtd
  sudo usermod -aG libvirt,kvm "$USER"
  sudo virsh net-autostart default 2>/dev/null || true
  sudo virsh net-start default 2>/dev/null || true

  local virtio_dir="$HOME/Downloads"
  local virtio_iso="${virtio_dir}/virtio-win.iso"
  mkdir -p "$virtio_dir"
  if [[ ! -f "$virtio_iso" ]]; then
    log "Downloading official Fedora virtio-win.iso (Windows VM drivers)..."
    curl -fL --progress-bar \
      -o "$virtio_iso" \
      https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso \
      || warn "Could not download virtio-win.iso automatically (you can download it later)."
  fi
  ok "KVM/virt-manager ready (re-login/reboot for libvirt group). VirtIO ISO: ${virtio_iso}"
}

step_remote() {
  log "Installing Tailscale & enabling OpenSSH server..."
  if ! command -v tailscale >/dev/null 2>&1; then
    curl -fsSL https://tailscale.com/install.sh | sh
  fi
  sudo systemctl enable --now tailscaled

  sudo dnf install -y openssh-server
  sudo systemctl enable --now sshd
  if command -v firewall-cmd >/dev/null 2>&1; then
    sudo firewall-cmd --permanent --add-service=ssh >/dev/null 2>&1 || true
    sudo firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  ok "Tailscale + sshd ready. Run 'sudo tailscale up' to sign in."
}

step_terminal() {
  log "Installing yz-terminal..."
  curl -fsSL https://raw.githubusercontent.com/y3tzer/yz-terminal/main/install.sh | bash
  ok "yz-terminal installed"
}

if [[ "$INTERACTIVE" == true ]]; then
  printf "\n${BOLD}=== Fedora Fast Network & Post-Install Setup ===${RESET}\n\n"
  step_net
  step_dnf

  if ask_yn "Enable RPM Fusion + Flathub and run dnf upgrade now?" "y"; then
    step_repos
    step_upgrade
  fi
  if ask_yn "Install NVIDIA drivers (RTX) + full multimedia codecs?" "y"; then
    step_repos
    step_nvidia
  fi
  if ask_yn "Install QEMU/KVM + virt-manager + virtio-win.iso for Windows 10 VM?" "y"; then
    step_vm
  fi
  if ask_yn "Install Tailscale + enable SSH server?" "y"; then
    step_remote
  fi
  if ask_yn "Install yz-terminal (Zsh + Starship + yzfetch + yzls)?" "y"; then
    step_terminal
  fi
else
  [[ "$DO_NET" == true ]] && step_net
  [[ "$DO_DNF" == true ]] && step_dnf
  [[ "$DO_REPOS" == true ]] && step_repos
  [[ "$DO_UPGRADE" == true ]] && step_upgrade
  [[ "$DO_NVIDIA" == true ]] && step_nvidia
  [[ "$DO_VM" == true ]] && step_vm
  [[ "$DO_REMOTE" == true ]] && step_remote
  [[ "$DO_TERMINAL" == true ]] && step_terminal
fi

printf "\n${GREEN}${BOLD}Done!${RESET} Reboot when ready so kernel, NVIDIA driver, and libvirt group take effect.\n"
