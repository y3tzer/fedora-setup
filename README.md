# fedora-setup

Fast network, DNF5 turbo, and post-install setup script for Fedora Workstation (41–45+).

## Quick Start (Right After Fedora Welcome)

With `git`:
```bash
git clone https://github.com/y3tzer/fedora-setup.git
cd fedora-setup
./setup.sh --fast
```

Or without `git` (fresh Fedora install):
```bash
curl -fsSL https://raw.githubusercontent.com/y3tzer/fedora-setup/main/setup.sh -o setup.sh && chmod +x setup.sh && ./setup.sh --fast
```

### 2. Or run interactive mode (boosts network + DNF first, then prompts for NVIDIA, KVM VM, Tailscale/SSH, and `yz-terminal`)
```bash
./setup.sh
```

### 3. Modular flags
```bash
./setup.sh --net       # TCP BBR + fq + socket buffers + Wi-Fi powersave off + Cloudflare/Google fallback DNS
./setup.sh --dnf       # DNF5 12 parallel downloads + IPv4 preference + fast mirror failover
./setup.sh --upgrade   # RPM Fusion (Free/Nonfree) + Flathub + dnf upgrade --refresh
./setup.sh --nvidia    # NVIDIA drivers (akmod-nvidia + CUDA + VAAPI) + full ffmpeg/GStreamer codecs
./setup.sh --vm        # QEMU/KVM + virt-manager + OVMF + swtpm + SPICE USB redirect + virtio-win.iso
./setup.sh --remote    # Tailscale + OpenSSH server
./setup.sh --terminal  # Install yz-terminal
./setup.sh --all       # Run everything in order
```
