#!/usr/bin/env bash
# =============================================================================
# Shell Alias Configuration
# Run as your normal user (NOT root)
# Appends aliases to ~/.bashrc and ~/.zshrc if present
# =============================================================================
set -euo pipefail

GREEN='\033[0;32m'; CYAN='\033[0;36m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }

# =============================================================================
# CONFIGURATION — add/remove aliases here
# Format: "alias_name=command"
# Quotes around the command are added automatically if it contains spaces
# =============================================================================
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
# GENERATOR
# =============================================================================

BLOCK_START="# >>> ubuntu-setup aliases >>>"
BLOCK_END="# <<< ubuntu-setup aliases <<<"

build_alias_block() {
    echo "$BLOCK_START"
    for entry in "${ALIASES[@]}"; do
        local alias_name="${entry%%=*}"
        local alias_cmd="${entry#*=}"
        echo "alias ${alias_name}='${alias_cmd}'"
    done
    echo "$BLOCK_END"
}

apply_to_file() {
    local rcfile="$1"

    if [[ ! -f "$rcfile" ]]; then
        info "  $rcfile not found, skipping"
        return
    fi

    # Remove any previous block from this script so we don't stack duplicates
    if grep -q "$BLOCK_START" "$rcfile" 2>/dev/null; then
        info "  Replacing existing alias block in $rcfile"
        # Use a temp file to strip the old block
        local tmp
        tmp=$(mktemp)
        awk "/$BLOCK_START/{found=1} !found{print} /$BLOCK_END/{found=0}" \
            "$rcfile" > "$tmp"
        mv "$tmp" "$rcfile"
    fi

    # Append fresh block
    echo "" >> "$rcfile"
    build_alias_block >> "$rcfile"
    success "  Aliases written to $rcfile"
}

main() {
    [[ $EUID -eq 0 ]] && {
        echo "Run as your normal user, not root." >&2
        exit 1
    }

    echo
    echo -e "${CYAN}=============================================${NC}"
    echo -e "${CYAN}  Shell Alias Configuration                   ${NC}"
    echo -e "${CYAN}=============================================${NC}"
    echo

    info "Aliases to configure:"
    for entry in "${ALIASES[@]}"; do
        echo "    ${entry%%=*}  =>  ${entry#*=}"
    done
    echo

    apply_to_file "$HOME/.bashrc"
    apply_to_file "$HOME/.zshrc"

    echo
    success "Done. Run 'source ~/.bashrc' (or open a new terminal) to activate."
    echo
}

main "$@"
