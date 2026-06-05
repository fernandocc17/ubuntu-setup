#!/usr/bin/env bash
# =============================================================================
# Autostart Configuration Script
# Run as your normal user (NOT root)
# Creates .desktop entries in ~/.config/autostart/
# =============================================================================
set -euo pipefail

AUTOSTART_DIR="$HOME/.config/autostart"
mkdir -p "$AUTOSTART_DIR"

GREEN='\033[0;32m'; CYAN='\033[0;36m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }

# =============================================================================
# CONFIGURATION — add/remove entries here
# Format: "Name|Exec|Comment|Delay(seconds)"
# Delay wraps the exec in a sleep so it doesn't all slam at login simultaneously
# =============================================================================
AUTOSTART_APPS=(
    "Superproductivity|superproductivity|Task manager|3"
    "Thunderbird|thunderbird|Email client|5"
    "Mattermost|mattermost-desktop|Team messaging|7"
    "Firefox|firefox|Web browser|8"
    "Gemini|gemini-desktop|Gemini AI desktop|10"
    "Claude|claude-desktop|Claude AI desktop|12"
    "Obsidian|obsidian|Knowledge base|14"
    "WhatsApp|whatsapp-linux-app|WhatsApp desktop|16"
    "Bitwarden|bitwarden|Password manager|2"
)

# =============================================================================
# GENERATOR
# =============================================================================

write_autostart_entry() {
    local name="$1"
    local exec_cmd="$2"
    local comment="$3"
    local delay="$4"
    local filename
    filename="$AUTOSTART_DIR/$(echo "$name" | tr '[:upper:]' '[:lower:]' | tr ' ' '-').desktop"

    cat > "$filename" <<EOF
[Desktop Entry]
Type=Application
Name=${name}
Comment=${comment}
Exec=bash -c "sleep ${delay} && ${exec_cmd}"
Icon=${exec_cmd%% *}
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
EOF

    chmod 644 "$filename"
    success "  Written: $filename"
}

main() {
    echo
    echo -e "${CYAN}=============================================${NC}"
    echo -e "${CYAN}  Autostart Configuration                     ${NC}"
    echo -e "${CYAN}=============================================${NC}"
    echo

    info "Target directory: $AUTOSTART_DIR"
    echo

    for entry in "${AUTOSTART_APPS[@]}"; do
        IFS='|' read -r name exec_cmd comment delay <<< "$entry"

        # Verify the binary exists before writing the entry
        # For snaps the binary is usually in /snap/bin
        local resolved_exec
        resolved_exec=$(command -v "$exec_cmd" 2>/dev/null \
            || command -v "/snap/bin/$exec_cmd" 2>/dev/null \
            || echo "")

        if [[ -z "$resolved_exec" ]]; then
            warn "  Binary not found for '$name' ($exec_cmd) — writing entry anyway (may not be installed yet)"
        fi

        write_autostart_entry "$name" "$exec_cmd" "$comment" "$delay"
    done

    echo
    success "Autostart entries written. They will take effect on next login."
    echo
    echo -e "  To list them:  ${CYAN}ls -la $AUTOSTART_DIR${NC}"
    echo -e "  To disable one: delete or set ${CYAN}X-GNOME-Autostart-enabled=false${NC} in the .desktop file"
    echo
}

main "$@"
