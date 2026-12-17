#!/bin/bash
# Ubuntu development package baseline.
# Git and GitHub tooling are intentionally not installed by this module.

configure_ubuntu_command_names() {
    [ "$DRY_RUN" = true ] && {
        log_dryrun "Would provide user-local 'fd' and 'bat' command names when only fdfind/batcat exist"
        return 0
    }

    mkdir -p "${HOME}/.local/bin"
    if command -v fdfind &>/dev/null && ! command -v fd &>/dev/null; then
        ln -sfn "$(command -v fdfind)" "${HOME}/.local/bin/fd"
    fi
    if command -v batcat &>/dev/null && ! command -v bat &>/dev/null; then
        ln -sfn "$(command -v batcat)" "${HOME}/.local/bin/bat"
    fi
}

setup_packages() {
    [ "$UPDATE_ONLY" = true ] && return 0

    local package available=()
    for package in ca-certificates curl openssh-client vim tmux zsh ripgrep fd-find bat eza fzf jq \
        unzip rsync shellcheck shfmt build-essential; do
        if [ "$DRY_RUN" = true ] || apt-cache show "$package" &>/dev/null; then
            available+=("$package")
        else
            log_warning "Package '$package' is unavailable from configured APT repositories; skipping"
        fi
    done
    if [ "${#available[@]}" -gt 0 ]; then
        pkg_install "${available[@]}" || return 1
    fi
    configure_ubuntu_command_names || return 1
    log_success "Ubuntu package baseline installed"
}
