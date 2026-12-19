#!/bin/bash
set -euo pipefail

REPO_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT

export HOME="$TEST_DIR/home"
export XDG_STATE_HOME="$TEST_DIR/state"
export DRY_RUN=false
export FORCE_INSTALL=false
export UPDATE_ONLY=false
mkdir -p "$HOME" "$TEST_DIR/fixture/dotfiles" "$TEST_DIR/bin"
SCRIPT_DIR="$TEST_DIR/fixture"
export SCRIPT_DIR

# shellcheck disable=SC1091
source "$REPO_DIR/config/variables.sh"

assert_eq() {
    local expected=$1 actual=$2 message=$3
    if [ "$expected" != "$actual" ]; then
        printf 'FAIL: %s\nexpected: %s\nactual:   %s\n' "$message" "$expected" "$actual" >&2
        exit 1
    fi
}

printf 'one\n' >"$SCRIPT_DIR/dotfiles/.sample"
deploy_dotfile .sample
assert_eq one "$(<"$HOME/.sample")" "fresh deployment"
assert_eq true "$DEPLOY_CHANGED" "fresh deployment change flag"

deploy_dotfile .sample
assert_eq false "$DEPLOY_CHANGED" "identical second deployment is re-entrant"

printf 'two\n' >"$SCRIPT_DIR/dotfiles/.sample"
deploy_dotfile .sample
assert_eq two "$(<"$HOME/.sample")" "unchanged managed file receives repository update"

printf 'local edit\n' >"$HOME/.sample"
printf 'three\n' >"$SCRIPT_DIR/dotfiles/.sample"
deploy_dotfile .sample
assert_eq three "$(<"$HOME/.sample")" "locally edited file is replaced by managed update"
assert_eq 'local edit' "$(<"$BACKUP_DIR/.sample")" "local edit is backed up"

before=$(hash_file "$HOME/.sample")
if deploy_dotfile .missing 2>/dev/null; then
    echo "FAIL: missing source unexpectedly deployed" >&2
    exit 1
fi
after=$(hash_file "$HOME/.sample")
assert_eq "$before" "$after" "failed source leaves existing files untouched"

DRY_RUN=true
printf 'four\n' >"$SCRIPT_DIR/dotfiles/.sample"
deploy_dotfile .sample >/dev/null
assert_eq three "$(<"$HOME/.sample")" "dry-run does not deploy"

# A failed backup must leave the active file in place and report failure.
(
    DRY_RUN=false
    touch "$TEST_DIR/not-a-directory"
    mkdir -p "$TEST_DIR/copy-blocked/.sample"
    for BACKUP_DIR in "$TEST_DIR/not-a-directory" "$TEST_DIR/copy-blocked"; do
        if deploy_dotfile .sample >/dev/null 2>&1; then
            echo "FAIL: deployment succeeded even though the backup failed" >&2
            exit 1
        fi
        assert_eq three "$(<"$HOME/.sample")" "backup failure preserves the original file"
        assert_eq false "$DEPLOY_CHANGED" "backup failure does not report a deployment"
    done
    if compgen -G "$HOME/.sample.tmp.*" >/dev/null; then
        echo "FAIL: backup failure left a staged dotfile behind" >&2
        exit 1
    fi
)

# Verify APT argument handling, status propagation, and dry-run behavior.
cat >"$TEST_DIR/bin/apt-get" <<EOF
#!/bin/bash
printf '%s\n' "\$@" >"$TEST_DIR/apt-args"
if [ "\$1" = update ]; then exit 100; fi
EOF
chmod +x "$TEST_DIR/bin/apt-get"
PATH="$TEST_DIR/bin:$PATH"
SUDO=""
configure_package_manager apt
pkg_update >/dev/null
[ ! -e "$TEST_DIR/apt-args" ] || { echo "FAIL: dry-run executed apt-get" >&2; exit 1; }

DRY_RUN=false
apt_status=0
pkg_update || apt_status=$?
assert_eq 100 "$apt_status" "APT update preserves nonzero exit status"
assert_eq update "$(<"$TEST_DIR/apt-args")" "APT update arguments"
pkg_install vim tmux
assert_eq $'install\n-y\nvim\ntmux' "$(<"$TEST_DIR/apt-args")" "APT install arguments"
rm -f "$TEST_DIR/apt-args"

# Verify the shared wrappers still support macOS.
(
    configure_package_manager brew
    assert_eq true "$IS_MACOS" "Homebrew selects macOS"
    assert_eq 'brew install' "${PKG_INSTALL_CMD[*]}" "Homebrew install command"
)

# Default-shell changes target the invoking account, not root or $SHELL.
(
    source "$REPO_DIR/config/zsh.sh"
    IS_MACOS=false
    SUDO=mock_sudo
    USER=other-user
    SUDO_USER=other-sudo-user
    zsh_bin="$TEST_DIR/bin/zsh"
    zsh_alias="$TEST_DIR/bin/zsh-alias"
    calls="$TEST_DIR/chsh-calls"
    printf '#!/bin/bash\n' >"$zsh_bin"
    chmod +x "$zsh_bin"
    ln -s "$zsh_bin" "$zsh_alias"
    # Stub the /etc/shells check and all account-changing commands.
    grep() { [ "${4:-}" = /etc/shells ]; }
    id() { [ "$1" = -un ] && printf 'login-user\n'; }
    getent() {
        [ "$*" = 'passwd login-user' ] || return 1
        printf 'login-user:x:1000:1000::%s:%s\n' "$HOME" "$account_shell"
    }
    mock_sudo() {
        printf '%s\n' "$@" >"$calls"
        return "$sudo_status"
    }
    chsh() { printf '%s\n' "$@" >"$calls"; }

    SHELL="$zsh_bin"
    account_shell=/bin/bash
    sudo_status=0
    change_default_shell >"$TEST_DIR/chsh.log"
    assert_eq "$(printf 'chsh\n-s\n%s\n--\nlogin-user' "$zsh_bin")" "$(<"$calls")" \
        "Ubuntu changes the invoking account even when the environment says Zsh"
    rm -f "$calls"

    SHELL=/bin/bash
    account_shell="$zsh_alias"
    change_default_shell >"$TEST_DIR/chsh.log"
    [ ! -e "$calls" ] || { echo "FAIL: an equivalent Zsh path triggered chsh" >&2; exit 1; }
    command grep -Fq 'Zsh is already the default shell' "$TEST_DIR/chsh.log"

    account_shell=/bin/bash
    DRY_RUN=true
    change_default_shell >"$TEST_DIR/chsh.log"
    [ ! -e "$calls" ] || { echo "FAIL: dry-run executed chsh" >&2; exit 1; }
    command grep -Fq "Would run: mock_sudo chsh -s $zsh_bin -- login-user" "$TEST_DIR/chsh.log"

    DRY_RUN=false
    sudo_status=1
    change_default_shell >"$TEST_DIR/chsh.log"
    command grep -Fq "Run manually: mock_sudo chsh -s $zsh_bin -- login-user" "$TEST_DIR/chsh.log"

    IS_MACOS=true
    SUDO=""
    change_default_shell >"$TEST_DIR/chsh.log"
    assert_eq "$(printf '%s\n' -s "$zsh_bin")" "$(<"$calls")" "macOS still uses unprivileged chsh"
)

# Docker uses the Ubuntu repository and selected release codename.
(
    source "$REPO_DIR/config/docker.sh"
    DRY_RUN=true
    UBUNTU_RELEASE_CODENAME=noble
    dpkg() { printf 'arm64\n'; }
    install_docker_apt >"$TEST_DIR/docker.log"
    grep -Fq "Docker's official Ubuntu repository for noble/arm64" "$TEST_DIR/docker.log"
)

# Exercise Docker's source migration against a temporary APT config directory.
(
    source "$REPO_DIR/config/docker.sh"
    apt_dir="$TEST_DIR/apt"
    sources_dir="$apt_dir/sources.list.d"
    mkdir -p "$sources_dir"
    key="$TEST_DIR/docker-key"
    source_file="$TEST_DIR/docker-source"
    legacy_list="$sources_dir/docker.list"
    legacy_entry='deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu noble stable'
    printf 'test key\n' >"$key"
    printf 'Types: deb\nURIs: https://download.docker.com/linux/ubuntu\nSuites: noble\nComponents: stable\nSigned-By: /etc/apt/keyrings/docker.asc\n' >"$source_file"

    _configure_docker_apt_repo "$apt_dir" "$key" "$source_file"
    cmp "$source_file" "$sources_dir/docker.sources"
    cmp "$key" "$apt_dir/keyrings/docker.asc"

    printf '%s\n' "$legacy_entry" >"$legacy_list"
    _configure_docker_apt_repo "$apt_dir" "$key" "$source_file"
    [ ! -e "$legacy_list" ] || { echo "FAIL: the conflicting Docker source is still active" >&2; exit 1; }
    cmp "$source_file" "$sources_dir/docker.sources"
    _configure_docker_apt_repo "$apt_dir" "$key" "$source_file"
    shopt -s nullglob
    backups=("$sources_dir"/.startup-docker.list.*)
    assert_eq 1 "${#backups[@]}" "migration saves one backup and is safe to rerun"
    assert_eq "$legacy_entry" "$(<"${backups[0]}")" "migration preserves the old repository entry"

    custom_entry=$legacy_entry$'\ndeb https://example.invalid/linux noble stable'
    printf '%s\n' "$custom_entry" >"$legacy_list"
    if _configure_docker_apt_repo "$apt_dir" "$key" "$source_file" >/dev/null 2>&1; then
        echo "FAIL: migration accepted a customized docker.list" >&2
        exit 1
    fi
    assert_eq "$custom_entry" "$(<"$legacy_list")" "custom APT source is left untouched"

    printf '%s\n' "$legacy_entry" >"$legacy_list"
    run_privileged() {
        if [ "$1" = mv ] && [ "$4" = "$sources_dir/docker.sources" ]; then
            return 1
        fi
        "$@"
    }
    if _configure_docker_apt_repo "$apt_dir" "$key" "$source_file" >/dev/null 2>&1; then
        echo "FAIL: migration succeeded despite failing to publish docker.sources" >&2
        exit 1
    fi
    assert_eq "$legacy_entry" "$(<"$legacy_list")" "failed publication restores the legacy APT source"
    cmp "$source_file" "$sources_dir/docker.sources"
)

# Smoke-test the Linux CLI even when the test host is macOS.
cat >"$TEST_DIR/bin/uname" <<'EOF'
#!/bin/bash
printf 'Linux\n'
EOF
chmod +x "$TEST_DIR/bin/uname"

assert_cli_status() {
    local expected=$1 actual=0
    shift
    SUDO_USER= bash "$@" >"$TEST_DIR/cli.log" 2>&1 || actual=$?
    if [ "$actual" != "$expected" ]; then
        printf '%s\n' "$(<"$TEST_DIR/cli.log")" >&2
    fi
    assert_eq "$expected" "$actual" "Linux CLI status for $*"
}

# These inputs must stop before loading any provisioning code, even without --dry-run.
mkdir -p "$TEST_DIR/preflight/config"
cp "$REPO_DIR/linux_installer.sh" "$TEST_DIR/preflight/"
printf 'exit 98\n' >"$TEST_DIR/preflight/config/variables.sh"
for flag in --enable-ssh --enable-firewall --harden-sshd; do
    assert_cli_status 2 "$TEST_DIR/preflight/linux_installer.sh" --update "$flag"
done
SSH_CONNECTION='192.0.2.1 55000 192.0.2.2 2222' \
    assert_cli_status 1 "$TEST_DIR/preflight/linux_installer.sh" --enable-firewall --enable-ssh

# Run full CLI smoke checks on Ubuntu; elsewhere the installer must reject the host.
if [ -r /etc/os-release ] && (unset ID; . /etc/os-release && [ "${ID:-}" = ubuntu ]); then
    assert_cli_status 0 "$REPO_DIR/linux_installer.sh" --profile server --dry-run
    grep -Fq 'apt-get install -y unattended-upgrades apt-listchanges' "$TEST_DIR/cli.log"
    assert_cli_status 0 "$REPO_DIR/linux_installer.sh" --profile workstation --dry-run --generate-ssh-key --enable-ssh
    grep -Fq 'apt-get install -y openssh-server' "$TEST_DIR/cli.log"
    if grep -Eiq 'Would .*(firewall|ufw|sshd_config|unattended-upgrades)' "$TEST_DIR/cli.log"; then
        echo "FAIL: workstation with --enable-ssh should not configure firewall, SSH hardening, or unattended upgrades" >&2
        exit 1
    fi
else
    assert_cli_status 1 "$TEST_DIR/preflight/linux_installer.sh" --dry-run
    grep -Fq 'This installer is for Ubuntu only' "$TEST_DIR/cli.log"
fi
[ ! -e "$TEST_DIR/apt-args" ] || { echo "FAIL: installer smoke tests executed apt-get" >&2; exit 1; }

# Firewall opt-in changes activation only, not SSH allows or configured defaults.
(
    source "$REPO_DIR/config/linux_hardening.sh"
    DRY_RUN=false
    UPDATE_ONLY=false
    PROFILE=workstation
    ENABLE_SSH=false
    ENABLE_FIREWALL=false
    HARDEN_SSHD=false
    calls="$TEST_DIR/firewall-calls"
    pkg_install() { printf 'install %s\n' "$*" >>"$calls"; }
    run_privileged() {
        printf '%s\n' "$*" >>"$calls"
        if [ "$*" = 'env LC_ALL=C ufw status' ]; then
            printf 'Status: %s\n' "$ufw_status"
        fi
    }

    setup_linux_hardening
    [ ! -e "$calls" ] || { echo "FAIL: firewall changed without opt-in" >&2; exit 1; }

    ENABLE_FIREWALL=true
    ufw_status=inactive
    setup_linux_hardening >/dev/null
    assert_eq $'install ufw\nenv LC_ALL=C ufw status\nufw --force enable' "$(<"$calls")" "UFW activates without editing rules"

    : >"$calls"
    ufw_status=active
    setup_linux_hardening >/dev/null
    assert_eq $'install ufw\nenv LC_ALL=C ufw status' "$(<"$calls")" "active UFW is not re-enabled"

    : >"$calls"
    UPDATE_ONLY=true
    ENABLE_SSH=true
    HARDEN_SSHD=true
    setup_linux_hardening
    assert_eq '' "$(<"$calls")" "plugin-only update skips system policy even when flags are set"
)

for script in "$REPO_DIR"/*.sh "$REPO_DIR"/config/*.sh "$REPO_DIR"/test/*.sh; do
    bash -n "$script"
done

printf 'PASS: dotfile deployment and backup failures, package wrappers, default shell, Docker APT migration, Ubuntu installer and policy checks, and syntax\n'
