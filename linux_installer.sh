#!/bin/bash
# Ubuntu development environment installer
#
# Usage:
#   Local:  bash linux_installer.sh [options]
#   Remote: curl -fsSL URL | bash -s -- [options]

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

if [ "$(uname -s)" != Linux ]; then
    echo -e "${RED}Error: This installer is for Ubuntu only.${NC}" >&2
    exit 1
fi

FORCE_INSTALL=false
UPDATE_ONLY=false
DRY_RUN=false
PROFILE=server
WITH_DOCKER=false
DOCKER_GROUP=false
ENABLE_FIREWALL=false
ENABLE_SSH=false
HARDEN_SSHD=false
GENERATE_SSH_KEY=false

usage() {
    cat <<'EOF'
Usage: linux_installer.sh [options] (Ubuntu only)

Options:
  --profile server|workstation  Select system policy (default: server)
  --with-docker                 Install Docker Engine
  --docker-group                Also add the current user to the root-equivalent docker group
  --enable-firewall             Enable UFW from a console; leave allow rules unchanged
  --enable-ssh                  Install and enable OpenSSH and fail2ban without changing firewall rules
  --harden-sshd                 Disable SSH password and root login (test key login first)
  --generate-ssh-key            Interactively generate a passphrase-protected client SSH key if missing
  --force                       Reinstall packages/plugins and redeploy managed configuration
  --update                      Update user plugins only; skip packages and system configuration
  --dry-run                     Print actions without changing the machine
  -h, --help                    Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case $1 in
        --profile)
            [ "$#" -ge 2 ] || { echo "--profile requires server or workstation" >&2; exit 2; }
            PROFILE=$2
            shift
            ;;
        --with-docker)      WITH_DOCKER=true ;;
        --docker-group)     WITH_DOCKER=true; DOCKER_GROUP=true ;;
        --enable-firewall)  ENABLE_FIREWALL=true ;;
        --enable-ssh)       ENABLE_SSH=true ;;
        --harden-sshd)      HARDEN_SSHD=true ;;
        --generate-ssh-key) GENERATE_SSH_KEY=true ;;
        --force)            FORCE_INSTALL=true ;;
        --update)           UPDATE_ONLY=true ;;
        --dry-run)          DRY_RUN=true ;;
        -h|--help)          usage; exit 0 ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
    shift
done

case "$PROFILE" in
    server|workstation) ;;
    *) echo "Invalid profile '$PROFILE'; expected server or workstation" >&2; exit 2 ;;
esac

if [ "$UPDATE_ONLY" = true ] && { [ "$ENABLE_FIREWALL" = true ] || [ "$ENABLE_SSH" = true ] || [ "$HARDEN_SSHD" = true ]; }; then
    echo "--update is plugin-only and cannot be combined with --enable-firewall, --enable-ssh, or --harden-sshd" >&2
    exit 2
fi

if [ "$ENABLE_FIREWALL" = true ] && [ -n "${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-}" ]; then
    if [ "$DRY_RUN" != true ]; then
        echo "Refusing to enable the firewall from an SSH session. Use a local or VM console." >&2
        exit 1
    fi
    echo "Dry run only: enabling the firewall requires a local or VM console." >&2
fi

# Check the actual distribution before downloading modules or running APT.
UBUNTU_RELEASE_CODENAME=$(
    unset ID VERSION_CODENAME UBUNTU_CODENAME
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release || exit 1
    fi
    if [ "${ID:-}" != ubuntu ]; then
        printf 'Error: This installer is for Ubuntu only (detected: %s).\n' "${ID:-unknown}" >&2
        exit 1
    fi
    printf '%s\n' "${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"
) || exit 1

export FORCE_INSTALL UPDATE_ONLY DRY_RUN PROFILE WITH_DOCKER DOCKER_GROUP
export ENABLE_FIREWALL ENABLE_SSH HARDEN_SSHD GENERATE_SSH_KEY

if [ "$EUID" -eq 0 ] && [ -n "${SUDO_USER:-}" ]; then
    echo -e "${RED}Do not run the installer with sudo; run it as your login user.${NC}" >&2
    echo "It invokes sudo only for the individual system operations that require it." >&2
    exit 1
fi
if [ "$HARDEN_SSHD" = true ] && [ "$EUID" -eq 0 ]; then
    echo "Run --harden-sshd as a non-root login user with tested key-based SSH access." >&2
    exit 1
fi

printf '%b\n' "${BLUE}======================================${NC}"
printf '%b\n' "${BLUE}  Ubuntu Development Environment Setup${NC}"
printf '%b\n' "${BLUE}======================================${NC}"
echo "  Profile: $PROFILE"
[ "$DRY_RUN" = true ] && echo "  [DRY-RUN MODE — no changes will be made]"
[ "$FORCE_INSTALL" = true ] && echo "  [FORCE mode]"
[ "$UPDATE_ONLY" = true ] && echo "  [UPDATE mode — user plugins only]"
[ "$WITH_DOCKER" = true ] && echo "  [Docker enabled]"
[ "$ENABLE_FIREWALL" = true ] && echo "  [Firewall setup requested]"
[ "$ENABLE_SSH" = true ] && echo "  [SSH server setup requested]"
[ "$HARDEN_SSHD" = true ] && echo "  [SSH hardening requested]"
echo

_self_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
if [ -n "$_self_dir" ] && [ -f "${_self_dir}/config/variables.sh" ]; then
    SCRIPT_DIR=$_self_dir
    LOCAL_MODE=true
else
    SCRIPT_DIR="/tmp/startup_installer_$$"
    LOCAL_MODE=false
    mkdir -p "$SCRIPT_DIR"
fi
unset _self_dir

cleanup() {
    if [ "${LOCAL_MODE:-true}" = false ] && [ -n "${SCRIPT_DIR:-}" ]; then
        rm -rf "$SCRIPT_DIR"
    fi
}
trap cleanup EXIT INT TERM

if [ "$LOCAL_MODE" = false ]; then
    export GITHUB_USER="${GITHUB_USER:-ranjithn}"
    export GITHUB_REPO="${GITHUB_REPO:-startup}"
    export GITHUB_REF="${GITHUB_REF:-${GITHUB_BRANCH:-master}}"
    export RAW_BASE_URL="https://raw.githubusercontent.com/${GITHUB_USER}/${GITHUB_REPO}/${GITHUB_REF}"
fi

source_config() {
    local config_file=$1
    if [ "$LOCAL_MODE" = true ]; then
        # shellcheck disable=SC1090
        source "${SCRIPT_DIR}/config/${config_file}"
    else
        local url="${RAW_BASE_URL}/config/${config_file}"
        if ! curl -fsSL "$url" -o "${SCRIPT_DIR}/${config_file}"; then
            echo "Failed to download $url" >&2
            return 1
        fi
        # shellcheck disable=SC1090
        source "${SCRIPT_DIR}/${config_file}"
    fi
}

source_config variables.sh || exit 1
configure_package_manager apt || exit 1

# Plugin-only updates are user-level. Dry-run also must not require sudo access.
if [ "$UPDATE_ONLY" = true ] || [ "$DRY_RUN" = true ]; then
    SUDO=$(command -v sudo 2>/dev/null || true)
    export SUDO
else
    check_sudo || exit 1
fi

if [ "$UPDATE_ONLY" != true ]; then
    log_info "Refreshing package metadata..."
    pkg_update || log_warning "Package metadata refresh had issues; package installs may fail"
fi

log_info "Loading installation modules..."
for module in packages.sh vim.sh tmux.sh zsh.sh docker.sh ssh.sh linux_hardening.sh; do
    source_config "$module" || exit 1
done

FAILED_STEPS=()
run_step() {
    local name=$1
    shift
    echo
    log_info "$name"
    if ! "$@"; then
        FAILED_STEPS+=("$name")
        log_error "$name failed"
    fi
}

run_step "Ubuntu package baseline" setup_packages
run_step "Vim" setup_vim
run_step "Tmux" setup_tmux
run_step "Zsh" setup_zsh
run_step "Docker" setup_docker
run_step "SSH client key" setup_ssh
run_step "Linux system policy" setup_linux_hardening

echo
if [ "${#FAILED_STEPS[@]}" -gt 0 ]; then
    printf '%b\n' "${RED}======================================${NC}"
    printf '%b\n' "${RED}  Installation completed with errors${NC}"
    printf '  - %s\n' "${FAILED_STEPS[@]}"
    exit 1
fi

printf '%b\n' "${GREEN}======================================${NC}"
printf '%b\n' "${GREEN}  Installation complete${NC}"
printf '%b\n' "${GREEN}======================================${NC}"
if [ "$UPDATE_ONLY" != true ]; then
    echo "Next steps:"
    echo "  1. Restart your terminal or run: source ~/.zshrc"
    echo "  2. Run 'p10k configure' if you use Powerlevel10k glyphs"
    [ "$WITH_DOCKER" = true ] && [ "$DOCKER_GROUP" != true ] && \
        echo "  3. Docker requires sudo unless you explicitly rerun with --docker-group or configure rootless mode"
    [ "$GENERATE_SSH_KEY" != true ] && \
        echo "  4. Generate a client key later with --generate-ssh-key if needed"
fi
exit 0
