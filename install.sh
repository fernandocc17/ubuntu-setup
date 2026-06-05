#!/usr/bin/env bash
# =============================================================================
# Ubuntu Desktop Provisioning Script
# Compatible with Ubuntu 26.04+ (and future releases)
# Run with: sudo ./install.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
header()  { echo -e "\n${BOLD}${CYAN}── $* ──${NC}"; }

# =============================================================================
# RESOLVE THE REAL USER (script runs as root via sudo)
# =============================================================================
REAL_USER="${SUDO_USER:-$USER}"
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)

if [[ -z "$REAL_USER" || "$REAL_USER" == "root" ]]; then
    error "Could not determine the real user. Run with: sudo ./install.sh (not as root directly)"
    exit 1
fi

run_as_user() {
    # Run a command as the real (non-root) user
    sudo -u "$REAL_USER" bash -c "$*"
}

require_root() {
    [[ $EUID -ne 0 ]] && { error "Run as root: sudo $0"; exit 1; }
}

# =============================================================================
# CONFIGURATION — edit these arrays to add/remove packages
# =============================================================================

APT_PACKAGES=(
    thunderbird
    xclip
    curl
    wget
    git
    build-essential
    gh
    jq
    htop
    net-tools
    vim
    tree
    python3-pip
    python3-venv
    # mm-calendar-status deps (Evolution Data Server + GObject bindings)
    python3-gi
    gir1.2-edataserver-1.2
    gir1.2-ecal-2.0
    # Claude-meter deps (GTK3 tray widget)
    gir1.2-gtk-3.0
    gir1.2-ayatanaappindicator3-0.1
    gnome-shell-extension-appindicator
)

SNAP_CLASSIC=(
    pycharm-professional
)

SNAP_CONFINED=(
    "superproductivity"
    "firefox"
    "gemini-desktop"
    "obsidian"
    "lxd"
    "juju"
    "bitwarden"
    "mattermost-desktop"
    "whatsapp-linux-app"
    "bottom"
)

BOTTOM_SNAP_CONNECTIONS=(
    "bottom:mount-observe"
    "bottom:hardware-observe"
    "bottom:system-observe"
    "bottom:process-control"
)

# Autostart apps: "Name|exec-command|Comment|delay_seconds"
AUTOSTART_APPS=(
    "Bitwarden|bitwarden|Password manager|2"
    "Superproductivity|superproductivity|Task manager|3"
    "Thunderbird|thunderbird|Email client|5"
    "Mattermost|mattermost-desktop|Team messaging|7"
    "Firefox|firefox|Web browser|8"
    "Gemini|gemini-desktop|Gemini AI desktop|10"
    "Claude|claude-desktop|Claude AI desktop|12"
    "Obsidian|obsidian|Knowledge base|14"
    "WhatsApp|whatsapp-linux-app|WhatsApp desktop|16"
)

# Shell aliases: "alias_name=command"
ALIASES=(
    "lss=ls -ltr"
    "snap=sudo snap"
    "lxc=sudo lxc"
    "reboot=sudo reboot"
    "poweroff=sudo poweroff"
)

# =============================================================================
# INSTALL FUNCTIONS
# =============================================================================

apt_install() {
    info "Installing APT packages: ${APT_PACKAGES[*]}"
    apt-get install -y "${APT_PACKAGES[@]}"
    success "APT packages installed"
}

snap_install_confined() {
    info "Installing confined snaps in parallel..."
    local pids=()
    for snap in "${SNAP_CONFINED[@]}"; do
        (
            if snap list "$snap" &>/dev/null; then
                info "  snap already installed: $snap"
            else
                info "  Installing snap: $snap"
                snap install "$snap" 2>&1 | sed "s/^/  [$snap] /" || \
                    warn "  Failed to install snap: $snap"
            fi
        ) &
        pids+=($!)
    done
    for pid in "${pids[@]}"; do wait "$pid" || true; done
    success "Confined snaps done"
}

snap_install_classic() {
    info "Installing classic snaps (sequential — snapd limitation)..."
    for snap in "${SNAP_CLASSIC[@]}"; do
        if snap list "$snap" &>/dev/null; then
            info "  snap already installed: $snap"
        else
            info "  Installing classic snap: $snap"
            snap install "$snap" --classic || warn "  Failed: $snap"
        fi
    done
    success "Classic snaps done"
}

configure_bottom_snap() {
    info "Connecting bottom snap interfaces..."
    for conn in "${BOTTOM_SNAP_CONNECTIONS[@]}"; do
        snap connect "$conn" || warn "  Could not connect: $conn"
    done
    success "bottom snap configured"
}

install_google_chrome() {
    if command -v google-chrome &>/dev/null || dpkg -l google-chrome-stable &>/dev/null 2>&1; then
        info "Google Chrome already installed, skipping"
        return
    fi
    info "Installing Google Chrome..."
    local TMP
    TMP=$(mktemp -d)
    wget -q -O "$TMP/chrome.deb" \
        "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
    apt-get install -y "$TMP/chrome.deb"
    rm -rf "$TMP"
    success "Google Chrome installed"
}

install_claude_desktop() {
    if command -v claude-desktop &>/dev/null; then
        info "claude-desktop already installed, skipping"
        return
    fi
    info "Adding claude-desktop APT repository..."
    curl -fsSL https://aaddrick.github.io/claude-desktop-debian/KEY.gpg \
        | gpg --dearmor -o /usr/share/keyrings/claude-desktop.gpg
    echo "deb [signed-by=/usr/share/keyrings/claude-desktop.gpg arch=amd64,arm64] \
https://aaddrick.github.io/claude-desktop-debian stable main" \
        | tee /etc/apt/sources.list.d/claude-desktop.list
    apt-get update -qq
    apt-get install -y claude-desktop
    success "claude-desktop installed"
}

install_displaylink() {
    if dpkg -l evdi-dkms &>/dev/null 2>&1; then
        info "DisplayLink already installed, skipping"
        return
    fi
    info "Adding Synaptics DisplayLink APT repository..."
    local KEYRING="/usr/share/keyrings/synaptics-displaylink.gpg"
    curl -fsSL "https://pkg.synaptics.com/keys/synaptics.pub.gpg" \
        | gpg --dearmor -o "$KEYRING" || {
            warn "Could not fetch Synaptics GPG key — skipping DisplayLink"
            warn "Add manually from: https://www.synaptics.com/products/displaylink-graphics/downloads/ubuntu"
            return
        }
    echo "deb [signed-by=${KEYRING}] https://pkg.synaptics.com/ubuntu noble main" \
        | tee /etc/apt/sources.list.d/synaptics-displaylink.list
    apt-get update -qq
    apt-get install -y evdi-dkms displaylink-driver || \
        warn "DisplayLink install failed — install manually from Synaptics site"
    success "DisplayLink installed"
}

install_nvidia_drivers() {
    info "Detecting GPU..."
    if ! lspci | grep -qi nvidia; then
        info "No NVIDIA GPU detected — skipping driver install"
        return
    fi
    info "NVIDIA GPU found. Installing drivers via ubuntu-drivers..."
    apt-get install -y ubuntu-drivers-common
    ubuntu-drivers autoinstall
    success "NVIDIA drivers installed (reboot required)"
}

# =============================================================================
# CUSTOM REPOS — interactive setup
# =============================================================================

setup_mm_calendar_status() {
    local INSTALL_DIR="/opt/fernandocc/mm-calendar-status"

    header "mm-calendar-status setup"

    # Reads Google Calendar through GNOME Evolution Data Server (EDS) locally.
    # No OAuth app or API key needed. Prereq: Google account connected in GNOME
    # Online Accounts with Calendar enabled, and GNOME Calendar opened once to sync.

    echo
    echo -e "${YELLOW}  BEFORE CONTINUING:${NC}"
    echo -e "  1. Open ${CYAN}Settings > Online Accounts${NC} and connect your Google account."
    echo -e "  2. Enable ${CYAN}Calendar${NC} for that account."
    echo -e "  3. Open the ${CYAN}GNOME Calendar${NC} app once and confirm your events show up."
    echo -e "  4. Have your Mattermost Personal Access Token ready:"
    echo -e "     ${CYAN}Mattermost > Avatar > Profile > Security > Personal Access Tokens${NC}"
    echo
    echo -e "  Press ENTER when ready to run the interactive installer..."
    read -r

    if [[ ! -d "$INSTALL_DIR" ]]; then
        info "Cloning mm-calendar-status..."
        git clone "https://github.com/fernandocc17/mm-calendar-status" "$INSTALL_DIR"
        chown -R "$REAL_USER:$REAL_USER" "$INSTALL_DIR"
    else
        info "Already cloned, pulling latest..."
        run_as_user "git -C '$INSTALL_DIR' pull"
    fi

    # The repo's own install.sh is fully interactive: lists EDS calendars, lets you
    # pick one, prompts for Mattermost token, verifies it, writes config.ini + token
    # file with correct permissions, runs a smoke test, installs the systemd user timer.
    info "Running mm-calendar-status interactive installer as $REAL_USER..."
    run_as_user "bash '$INSTALL_DIR/install.sh'"

    success "mm-calendar-status configured"
}

setup_claude_meter() {
    local INSTALL_DIR="/opt/fernandocc/Claude-meter-for-ubuntu"

    header "Claude-meter-for-ubuntu setup"

    # The widget reads ~/.claude/.credentials.json written by Claude Code (the CLI).
    # It hits the undocumented oauth/usage endpoint — no API key needed, just Claude
    # Code installed and logged in once. The widget does NOT refresh tokens on its own;
    # running `claude` periodically keeps the token alive.

    if [[ ! -d "$INSTALL_DIR" ]]; then
        info "Cloning Claude-meter-for-ubuntu..."
        git clone "https://github.com/fernandocc17/Claude-meter-for-ubuntu" "$INSTALL_DIR"
        chown -R "$REAL_USER:$REAL_USER" "$INSTALL_DIR"
    else
        info "Already cloned, pulling latest..."
        run_as_user "git -C '$INSTALL_DIR' pull"
    fi

    # Install the widget script to ~/.local/bin
    info "Installing claude_usage_widget.py to $REAL_HOME/.local/bin/..."
    run_as_user "mkdir -p '$REAL_HOME/.local/bin'"
    run_as_user "cp '$INSTALL_DIR/claude_usage_widget.py' '$REAL_HOME/.local/bin/'"
    run_as_user "chmod +x '$REAL_HOME/.local/bin/claude_usage_widget.py'"

    # Install Claude Code CLI (needed to obtain and refresh the OAuth token)
    if ! command -v claude &>/dev/null && ! run_as_user "command -v claude" &>/dev/null; then
        info "Installing Claude Code CLI..."
        run_as_user "curl -fsSL https://claude.ai/install.sh | bash"
        echo
        echo -e "${YELLOW}  Claude Code installed. You need to log in once to generate the OAuth token.${NC}"
        echo -e "  A browser window will open. Authenticate, then type ${CYAN}/exit${NC} in the Claude Code prompt."
        echo -e "  Press ENTER to launch Claude Code login now..."
        read -r
        run_as_user "claude"
    else
        info "Claude Code already installed"
    fi

    # Add autostart entry for the widget (separate from the main app autostart list)
    local AUTOSTART_DIR="$REAL_HOME/.config/autostart"
    run_as_user "mkdir -p '$AUTOSTART_DIR'"
    run_as_user "cat > '$AUTOSTART_DIR/claude-usage-widget.desktop' << 'DESKTOP'
[Desktop Entry]
Type=Application
Name=Claude Usage Widget
Exec=/usr/bin/python3 $REAL_HOME/.local/bin/claude_usage_widget.py
X-GNOME-Autostart-enabled=true
NoDisplay=true
DESKTOP"

    info "Starting the widget now..."
    run_as_user "pkill -f claude_usage_widget.py 2>/dev/null || true"
    run_as_user "nohup /usr/bin/python3 '$REAL_HOME/.local/bin/claude_usage_widget.py' >/tmp/claude-widget.log 2>&1 &"

    success "Claude-meter-for-ubuntu configured — tray widget started"
}

# =============================================================================
# AUTOSTART CONFIGURATION (runs as real user)
# =============================================================================

configure_autostart() {
    header "Autostart apps"

    local AUTOSTART_DIR="$REAL_HOME/.config/autostart"
    run_as_user "mkdir -p '$AUTOSTART_DIR'"

    for entry in "${AUTOSTART_APPS[@]}"; do
        IFS='|' read -r name exec_cmd comment delay <<< "$entry"
        local filename="$AUTOSTART_DIR/$(echo "$name" | tr '[:upper:]' '[:lower:]' | tr ' ' '-').desktop"

        run_as_user "cat > '$filename' <<EOF
[Desktop Entry]
Type=Application
Name=${name}
Comment=${comment}
Exec=bash -c \"sleep ${delay} && ${exec_cmd}\"
Icon=${exec_cmd%% *}
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
EOF"
        run_as_user "chmod 644 '$filename'"
        success "  Autostart: $name (delay: ${delay}s)"
    done

    success "Autostart entries written to $AUTOSTART_DIR"
}

# =============================================================================
# ALIAS CONFIGURATION (runs as real user)
# =============================================================================

configure_aliases() {
    header "Shell aliases"

    local BLOCK_START="# >>> ubuntu-setup aliases >>>"
    local BLOCK_END="# <<< ubuntu-setup aliases <<<"

    local ALIAS_BLOCK="$BLOCK_START"$'\n'
    for entry in "${ALIASES[@]}"; do
        local alias_name="${entry%%=*}"
        local alias_cmd="${entry#*=}"
        ALIAS_BLOCK+="alias ${alias_name}='${alias_cmd}'"$'\n'
    done
    ALIAS_BLOCK+="$BLOCK_END"

    for rcfile in "$REAL_HOME/.bashrc" "$REAL_HOME/.zshrc"; do
        [[ ! -f "$rcfile" ]] && continue

        # Strip old block if present
        if grep -q "$BLOCK_START" "$rcfile" 2>/dev/null; then
            local tmp
            tmp=$(mktemp)
            awk "/$BLOCK_START/{found=1} !found{print} /$BLOCK_END/{found=0}" "$rcfile" > "$tmp"
            cp "$tmp" "$rcfile"
            rm -f "$tmp"
        fi

        echo "" >> "$rcfile"
        echo "$ALIAS_BLOCK" >> "$rcfile"
        chown "$REAL_USER:$REAL_USER" "$rcfile"
        success "  Aliases written to $rcfile"
    done
}

# =============================================================================
# MAIN
# =============================================================================

main() {
    require_root

    echo
    echo -e "${BOLD}${CYAN}=============================================${NC}"
    echo -e "${BOLD}${CYAN}  Ubuntu Desktop Provisioning Script         ${NC}"
    echo -e "${BOLD}${CYAN}  Running as root — real user: $REAL_USER     ${NC}"
    echo -e "${BOLD}${CYAN}=============================================${NC}"
    echo

    # ── Fire background jobs ──────────────────────────────────────────────────
    header "Package installation (APT + snaps running in parallel)"
    apt-get update -qq

    apt_install &
    APT_PID=$!

    snap_install_confined &
    SNAP_CONFINED_PID=$!

    # ── While those run, collect interactive input for mm-calendar-status ─────
    # APT and snaps are churning in the background; we use this wait time to
    # walk through the interactive setup that needs a human at the keyboard.
    # mm-calendar-status goes first — it only needs the Google account connected
    # in GNOME (nothing we install) so it can run before anything finishes.
    setup_mm_calendar_status

    # ── Wait for background jobs before proceeding ────────────────────────────
    header "Waiting for APT + confined snaps to finish..."
    wait "$APT_PID"           || error "APT install had failures (check above)"
    wait "$SNAP_CONFINED_PID" || error "Snap confined install had failures (check above)"

    # ── Sequential installs ───────────────────────────────────────────────────
    snap_install_classic
    configure_bottom_snap
    install_google_chrome

    # claude-desktop before claude-meter (meter needs Claude Code logged in)
    install_claude_desktop

    install_displaylink
    install_nvidia_drivers

    # claude-meter runs after claude-desktop is installed — it installs Claude
    # Code CLI and triggers the OAuth login interactively
    setup_claude_meter

    # ── User-space configuration ──────────────────────────────────────────────
    configure_autostart
    configure_aliases

    # ── Done ──────────────────────────────────────────────────────────────────
    echo
    echo -e "${BOLD}${GREEN}=============================================${NC}"
    echo -e "${BOLD}${GREEN}  All done. Log out and back in to activate  ${NC}"
    echo -e "${BOLD}${GREEN}  autostart apps and shell aliases.           ${NC}"
    echo -e "${BOLD}${GREEN}  If NVIDIA drivers were installed, reboot.   ${NC}"
    echo -e "${BOLD}${GREEN}=============================================${NC}"
    echo
}

main "$@"
