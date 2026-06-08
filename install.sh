#!/usr/bin/env bash
# =============================================================================
# Ubuntu Desktop Provisioning Script
# Compatible with Ubuntu 26.04+
# Run with: sudo ./install.sh
# =============================================================================
set -eo pipefail

# -- Colors --------------------------------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
header()  { echo -e "\n${BOLD}${CYAN}-- $* --${NC}"; }

REAL_USER=""
REAL_HOME=""

require_root() {
    if [[ $EUID -ne 0 ]]; then
        error "Run as root: sudo $0"
        exit 1
    fi
}

resolve_real_user() {
    REAL_USER="${SUDO_USER:-}"
    if [[ -z "$REAL_USER" ]]; then
        error "Could not determine real user. Run with: sudo ./install.sh"
        exit 1
    fi
    local passwd_entry
    passwd_entry=$(getent passwd "$REAL_USER" 2>/dev/null) || passwd_entry=""
    if [[ -n "$passwd_entry" ]]; then
        REAL_HOME=$(echo "$passwd_entry" | cut -d: -f6)
    fi
    [[ -z "$REAL_HOME" ]] && REAL_HOME="/home/$REAL_USER"
    info "Real user: $REAL_USER  Home: $REAL_HOME"
}

run_as_user() {
    sudo -u "$REAL_USER" bash -c "$*"
}

# =============================================================================
# CONFIGURATION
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
    python3-gi
    gir1.2-edataserver-1.2
    gir1.2-ecal-2.0
    gir1.2-gtk-3.0
    gir1.2-ayatanaappindicator3-0.1
    gnome-shell-extension-appindicator
)

SNAP_CLASSIC=(
    pycharm-professional
    obsidian
)

SNAP_CONFINED=(
    superproductivity
    firefox
    gemini-desktop
    lxd
    juju
    bitwarden
    mattermost-desktop
    whatsapp-linux-app
    bottom
)

BOTTOM_SNAP_CONNECTIONS=(
    bottom:mount-observe
    bottom:hardware-observe
    bottom:system-observe
    bottom:process-control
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
    "SysMonitor|indicator-sysmonitor|System monitor tray|5"
)

# Shell aliases: "alias_name=command"
ALIASES=(
    "lss=ls -ltr"
    "snap=sudo snap"
    "lxc=sudo lxc"
    "reboot=sudo reboot"
    "poweroff=sudo poweroff"
    "update=sudo apt update"
    "upgrade=sudo apt upgrade"
    "install=sudo apt install"
)

# =============================================================================
# INSTALL FUNCTIONS
# =============================================================================

apt_install() {
    info "Installing APT packages..."
    apt-get install -y "${APT_PACKAGES[@]}"
    success "APT packages installed"
}

snap_install_confined() {
    info "Installing confined snaps in parallel..."
    local pids=()
    for pkg in "${SNAP_CONFINED[@]}"; do
        (
            if snap list "$pkg" &>/dev/null; then
                info "  already installed: $pkg"
            else
                snap install "$pkg" 2>&1 | sed "s/^/  [$pkg] /" || warn "  Failed: $pkg"
            fi
        ) &
        pids+=($!)
    done
    for pid in "${pids[@]}"; do wait "$pid" || true; done
    success "Confined snaps done"
}

snap_install_classic() {
    info "Installing classic snaps (sequential)..."
    for pkg in "${SNAP_CLASSIC[@]}"; do
        if snap list "$pkg" &>/dev/null; then
            info "  already installed: $pkg"
        else
            snap install "$pkg" --classic || warn "  Failed: $pkg"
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
    if command -v google-chrome &>/dev/null; then
        info "Google Chrome already installed, skipping"
        return
    fi
    info "Installing Google Chrome..."
    local TMP
    TMP=$(mktemp -d)
    wget -q -O "$TMP/chrome.deb" "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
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
    echo "deb [signed-by=/usr/share/keyrings/claude-desktop.gpg arch=amd64,arm64] https://aaddrick.github.io/claude-desktop-debian stable main" \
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
        | gpg --dearmor --yes -o "$KEYRING" || {
            warn "Could not fetch Synaptics GPG key - skipping DisplayLink"
            warn "Add manually from: https://www.synaptics.com/products/displaylink-graphics/downloads/ubuntu"
            return
        }
    echo "deb [signed-by=${KEYRING}] https://pkg.synaptics.com/ubuntu noble main" \
        | tee /etc/apt/sources.list.d/synaptics-displaylink.list
    apt-get update -qq
    apt-get install -y evdi-dkms displaylink-driver || warn "DisplayLink install failed"
    success "DisplayLink installed"
}

install_nvidia_drivers() {
    info "Detecting GPU..."
    if ! lspci | grep -qi nvidia; then
        info "No NVIDIA GPU detected - skipping"
        return
    fi
    info "NVIDIA GPU found. Installing drivers..."
    apt-get install -y ubuntu-drivers-common
    ubuntu-drivers install || ubuntu-drivers autoinstall || warn "ubuntu-drivers failed -- install GPU drivers manually"
    success "NVIDIA drivers installed (reboot required)"
}

# =============================================================================
# CUSTOM REPOS
# =============================================================================

setup_mm_calendar_status() {
    local INSTALL_DIR="/opt/fernandocc/mm-calendar-status"

    header "mm-calendar-status setup"

    echo
    echo -e "${YELLOW}  BEFORE CONTINUING:${NC}"
    echo -e "  1. Open ${CYAN}Settings > Online Accounts${NC} and connect your Google account."
    echo -e "  2. Enable ${CYAN}Calendar${NC} for that account."
    echo -e "  3. Open ${CYAN}GNOME Calendar${NC} once and confirm your events show up."
    echo -e "  4. Have your Mattermost Personal Access Token ready:"
    echo -e "     ${CYAN}Mattermost > Avatar > Profile > Security > Personal Access Tokens${NC}"
    echo
    echo -e "  Press ENTER when ready..."
    read -r

    mkdir -p /opt/fernandocc
    if [[ ! -d "$INSTALL_DIR" ]]; then
        info "Cloning mm-calendar-status..."
        git clone "https://github.com/fernandocc17/mm-calendar-status" "$INSTALL_DIR"
        chown -R "$REAL_USER:$REAL_USER" "$INSTALL_DIR"
    else
        info "Already cloned, pulling latest..."
        run_as_user "git -C '$INSTALL_DIR' pull"
    fi

    info "Running interactive installer as $REAL_USER..."
    if run_as_user "bash '$INSTALL_DIR/install.sh'"; then
        success "mm-calendar-status configured"
    else
        warn "mm-calendar-status installer failed or was skipped -- run it manually later: bash /opt/fernandocc/mm-calendar-status/install.sh"
    fi
}

setup_claude_meter() {
    local INSTALL_DIR="/opt/fernandocc/Claude-meter-for-ubuntu"

    header "Claude-meter-for-ubuntu setup"

    mkdir -p /opt/fernandocc
    if [[ ! -d "$INSTALL_DIR" ]]; then
        info "Cloning Claude-meter-for-ubuntu..."
        git clone "https://github.com/fernandocc17/Claude-meter-for-ubuntu" "$INSTALL_DIR"
        chown -R "$REAL_USER:$REAL_USER" "$INSTALL_DIR"
    else
        info "Already cloned, pulling latest..."
        run_as_user "git -C '$INSTALL_DIR' pull"
    fi

    info "Installing widget script to ~/.local/bin..."
    run_as_user "mkdir -p '$REAL_HOME/.local/bin'"
    run_as_user "cp '$INSTALL_DIR/claude_usage_widget.py' '$REAL_HOME/.local/bin/'"
    run_as_user "chmod +x '$REAL_HOME/.local/bin/claude_usage_widget.py'"

    if run_as_user "export PATH=\"$REAL_HOME/.local/bin:\$PATH\"; command -v claude" &>/dev/null; then
        info "Claude Code already installed"
    else
        info "Installing Claude Code CLI..."
        run_as_user "curl -fsSL https://claude.ai/install.sh | bash" || warn "Claude Code install failed"
    fi
    echo
    echo -e "${YELLOW}  ACTION REQUIRED:${NC} Open a new terminal and run: ${CYAN}claude${NC}"
    echo -e "  Log in via the browser, type ${CYAN}/exit${NC} when done."
    echo -e "  The tray widget needs this token to show your usage."
    echo -e "  Press ENTER when done (or to skip)..."
    read -r

    # Write autostart entry for the widget using printf (no heredoc issues)
    local AUTOSTART_DIR="$REAL_HOME/.config/autostart"
    run_as_user "mkdir -p '$AUTOSTART_DIR'"
    printf '[Desktop Entry]\nType=Application\nName=Claude Usage Widget\nExec=/usr/bin/python3 %s/.local/bin/claude_usage_widget.py\nX-GNOME-Autostart-enabled=true\nNoDisplay=true\n' \
        "$REAL_HOME" > "$AUTOSTART_DIR/claude-usage-widget.desktop"
    chown "$REAL_USER:$REAL_USER" "$AUTOSTART_DIR/claude-usage-widget.desktop"

    # Launch the widget now using the user's active display session
    local display
    local dbus
    display=$(su - "$REAL_USER" -c 'echo $DISPLAY' 2>/dev/null || echo ":0")
    dbus=$(su - "$REAL_USER" -c 'echo $DBUS_SESSION_BUS_ADDRESS' 2>/dev/null || echo "")

    info "Launching Claude meter widget..."
    if [[ -n "$dbus" ]]; then
        sudo -u "$REAL_USER"             DISPLAY="$display"             DBUS_SESSION_BUS_ADDRESS="$dbus"             nohup /usr/bin/python3 "$REAL_HOME/.local/bin/claude_usage_widget.py"             >/tmp/claude-widget.log 2>&1 &
        success "Claude-meter configured and running"
    else
        warn "Could not detect active display session -- widget will start on next login"
        success "Claude-meter configured"
    fi
}

# =============================================================================
# AUTOSTART CONFIGURATION
# =============================================================================

configure_autostart() {
    header "Autostart apps"

    local AUTOSTART_DIR="$REAL_HOME/.config/autostart"
    mkdir -p "$AUTOSTART_DIR"
    chown "$REAL_USER:$REAL_USER" "$AUTOSTART_DIR"

    for entry in "${AUTOSTART_APPS[@]}"; do
        IFS='|' read -r name exec_cmd comment delay <<< "$entry"
        local filename="$AUTOSTART_DIR/$(echo "$name" | tr '[:upper:]' '[:lower:]' | tr ' ' '-').desktop"

        printf '[Desktop Entry]\nType=Application\nName=%s\nComment=%s\nExec=bash -c "sleep %s && %s"\nIcon=%s\nHidden=false\nNoDisplay=false\nX-GNOME-Autostart-enabled=true\n' \
            "$name" "$comment" "$delay" "$exec_cmd" "$exec_cmd" > "$filename"
        chown "$REAL_USER:$REAL_USER" "$filename"
        chmod 644 "$filename"
        success "  Autostart: $name (delay: ${delay}s)"
    done

    success "Autostart entries written"
}

# =============================================================================
# ALIAS CONFIGURATION
# =============================================================================

configure_aliases() {
    header "Shell aliases"

    local BLOCK_START="# >>> ubuntu-setup aliases >>>"
    local BLOCK_END="# <<< ubuntu-setup aliases <<<"

    local ALIAS_BLOCK="$BLOCK_START"$'\n'
    for entry in "${ALIASES[@]}"; do
        ALIAS_BLOCK+="alias ${entry%%=*}='${entry#*=}'"$'\n'
    done
    ALIAS_BLOCK+="$BLOCK_END"

    for rcfile in "$REAL_HOME/.bashrc" "$REAL_HOME/.zshrc"; do
        [[ ! -f "$rcfile" ]] && continue
        if grep -q "$BLOCK_START" "$rcfile" 2>/dev/null; then
            local tmp
            tmp=$(mktemp)
            awk "/$BLOCK_START/{found=1} !found{print} /$BLOCK_END/{found=0}" "$rcfile" > "$tmp"
            cp "$tmp" "$rcfile"
            rm -f "$tmp"
        fi
        printf '\n%s\n' "$ALIAS_BLOCK" >> "$rcfile"
        chown "$REAL_USER:$REAL_USER" "$rcfile"
        success "  Aliases written to $rcfile"
    done
}

# =============================================================================
# INDICATOR-SYSMONITOR
# =============================================================================

install_indicator_sysmonitor() {
    header "indicator-sysmonitor"

    if ! grep -rq "fossfreedom" /etc/apt/sources.list.d/ 2>/dev/null; then
        info "Adding fossfreedom PPA..."
        add-apt-repository -y ppa:fossfreedom/indicator-sysmonitor
        apt-get update -qq
    fi

    if ! command -v indicator-sysmonitor &>/dev/null; then
        info "Installing indicator-sysmonitor..."
        apt-get install -y indicator-sysmonitor || warn "indicator-sysmonitor install failed"
    else
        info "indicator-sysmonitor already installed"
    fi

    info "Writing config..."
    cat > "$REAL_HOME/.indicator-sysmonitor.json" << 'JSONEOF'
{"custom_text": "CPU:{cpu} |  MEM:{mem} |  GPU:{nvgpu} |  NET:{net} |  IP:{publicip}", "interval": 2.0, "on_startup": false, "sensors": {"cpu\d*": ["Average CPU usage", true], "amdgpu": ["If CPU isnot AMD, this your eGPU", true], "amdgpu1": ["If CPU&GPU==AMD, this is the eGPU", true], "nvgpu": ["Nvidia GPU utilization", true], "mem": ["Physical memory in use.", true], "net": ["Network activity.", true], "netcomp": ["Network activity in Compact form.", true], "simpleNet": ["Simple Network activity.", true], "totalnet": ["Total Network activity.", true], "bat\d*": ["Battery capacity.", true], "fs//.+": ["Available space in file system.", true], "swap": ["Average swap usage", true], "upordown": ["Display if your internet connection is up or down", true], "publiccountry": ["Display your public country", true], "publiccountryiso": ["Display your public country ISO code", true], "publicip": ["Display your public IP address", true], "cputemp[FC]?": ["CPU temperature, optionally in Fahrenheit (F), default in Celsius (C)", true], "nvgputemp[FC]?": ["Nvidia GPU Temperature, optionally in Fahrenheit (F) default Celsius (C)", true]}}
JSONEOF
    chown "$REAL_USER:$REAL_USER" "$REAL_HOME/.indicator-sysmonitor.json"
    success "indicator-sysmonitor configured"
}

# =============================================================================
# MAIN
# =============================================================================

main() {
    require_root
    resolve_real_user
    START_TIME=$SECONDS

    echo
    echo -e "${BOLD}${CYAN}=============================================${NC}"
    echo -e "${BOLD}${CYAN}  Ubuntu Desktop Provisioning Script         ${NC}"
    echo -e "${BOLD}${CYAN}  Real user: $REAL_USER                      ${NC}"
    echo -e "${BOLD}${CYAN}=============================================${NC}"
    echo

    header "Step 1 - Package installation (APT + snaps in parallel)"
    apt-get update -qq

    apt_install &
    APT_PID=$!

    snap_install_confined &
    SNAP_CONFINED_PID=$!

    # Interactive setup runs while packages download in background
    setup_mm_calendar_status

    header "Waiting for APT + snaps to finish..."
    wait "$APT_PID"           || warn "APT had some failures - check output above"
    wait "$SNAP_CONFINED_PID" || warn "Snap had some failures - check output above"

    header "Step 2 - Sequential installs"
    snap_install_classic
    configure_bottom_snap
    install_google_chrome
    install_claude_desktop
    install_displaylink
    install_nvidia_drivers

    header "Step 3 - Claude meter (needs Claude Code login)"
    setup_claude_meter

    install_indicator_sysmonitor

    header "Step 4 - User configuration"
    configure_autostart
    configure_aliases

    ELAPSED=$(( SECONDS - START_TIME ))
    ELAPSED_H=$(( ELAPSED / 3600 ))
    ELAPSED_M=$(( (ELAPSED % 3600) / 60 ))
    ELAPSED_S=$(( ELAPSED % 60 ))
    if (( ELAPSED_H > 0 )); then
        ELAPSED_STR="${ELAPSED_H}h${ELAPSED_M}m${ELAPSED_S}s"
    elif (( ELAPSED_M > 0 )); then
        ELAPSED_STR="${ELAPSED_M}m${ELAPSED_S}s"
    else
        ELAPSED_STR="${ELAPSED_S}s"
    fi

    echo
    echo -e "${BOLD}${GREEN}=============================================${NC}"
    echo -e "${BOLD}${GREEN}  All done. Took ${ELAPSED_STR}               ${NC}"
    echo -e "${BOLD}${GREEN}  Log out and back in to activate autostart  ${NC}"
    echo -e "${BOLD}${GREEN}  and shell aliases.                          ${NC}"
    echo -e "${BOLD}${GREEN}  If NVIDIA drivers installed: reboot.        ${NC}"
    echo -e "${BOLD}${GREEN}=============================================${NC}"
    echo
}

main "$@"
