# ubuntu-setup

Provisioning scripts for a fresh Ubuntu desktop. Tested on 26.04+.

## Structure

```
ubuntu-setup/
├── install.sh              # Installs everything (run as root)
├── configure-autostart.sh  # Configures startup apps (run as user)
└── README.md
```

## Usage

```bash
git clone https://github.com/YOUR_USERNAME/ubuntu-setup.git
cd ubuntu-setup
chmod +x install.sh configure-autostart.sh
```

**Step 1 — Install everything (as root):**
```bash
sudo ./install.sh
```

**Step 2 — Configure startup apps (as your normal user):**
```bash
./configure-autostart.sh
```

**Step 3 — Configure shell aliases (as your normal user):**
```bash
./configure-aliases.sh
source ~/.bashrc
```

Then log out and back in. All autostart apps will launch with staggered delays.

---

## What gets installed

### Via APT
- thunderbird
- xclip
- curl, wget, git, build-essential
- google-chrome-stable (direct .deb from Google)
- claude-desktop (via aaddrick APT repo)
- DisplayLink / Synaptics drivers (if repo is reachable)

### Via snap (confined)
- superproductivity
- firefox
- gemini-desktop
- obsidian
- lxd
- juju
- bitwarden
- mattermost-desktop
- whatsapp-linux-app
- bottom (with all interface connections)

### Via snap (classic)
- pycharm-professional

### NVIDIA
Auto-detected via `lspci`. If an NVIDIA GPU is present, `ubuntu-drivers autoinstall` runs.

### Custom repos (cloned to /opt/fernandocc/)
- https://github.com/fernandocc17/mm-calendar-status
- https://github.com/fernandocc17/Claude-meter-for-ubuntu

---

## Adding packages

**Add an APT package:**
Edit `install.sh`, find the `APT_PACKAGES` array, add your package.

**Add a snap (confined):**
Edit `install.sh`, find the `SNAP_CONFINED` array, add the snap name.

**Add a snap (classic):**
Edit `install.sh`, find the `SNAP_CLASSIC` array, add the snap name.

---

## Adding startup apps

Edit `configure-autostart.sh`, find the `AUTOSTART_APPS` array.

Format: `"Name|exec-command|Comment|Delay in seconds"`

Example:
```bash
AUTOSTART_APPS=(
    ...
    "Slack|slack|Team chat|18"
)
```

Delays are staggered intentionally so login isn't a massacre.

---

## Adding shell aliases

Edit `configure-aliases.sh`, find the `ALIASES` array.

Format: `"alias_name=command"`

```bash
ALIASES=(
    ...
    "k=kubectl"
    "gs=git status"
)
```

Re-run `./configure-aliases.sh` any time you change it. It replaces the previous block cleanly, no duplicates.

---

## Notes

- `install.sh` must run as root (`sudo`).
- `configure-autostart.sh` must run as your normal user, not root.
- Snap parallel installs are best-effort; snapd serializes internally but we fire them concurrently anyway to reduce wait time.
- DisplayLink repo URL may change. Check: https://www.synaptics.com/products/displaylink-graphics/downloads/ubuntu
- The claude-desktop APT repo key URL is: https://aaddrick.github.io/claude-desktop-debian/KEY.gpg
