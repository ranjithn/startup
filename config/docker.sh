#!/bin/bash
# Optional Docker Engine installation. Disabled unless --with-docker is used.

install_docker_apt() {
    local codename=${UBUNTU_RELEASE_CODENAME:-} arch key_tmp source_tmp
    [ -n "$codename" ] || { log_error "Cannot determine Ubuntu release codename for Docker"; return 1; }
    arch=$(dpkg --print-architecture) || return 1

    if [ "$DRY_RUN" = true ]; then
        log_dryrun "Would configure Docker's official Ubuntu repository for $codename/$arch"
        pkg_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
        return
    fi

    pkg_install ca-certificates curl || return 1
    key_tmp=$(mktemp) || return 1
    source_tmp=$(mktemp) || { rm -f "$key_tmp"; return 1; }
    if ! curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$key_tmp"; then
        rm -f "$key_tmp" "$source_tmp"
        log_error "Failed to download Docker repository key"
        return 1
    fi
    cat >"$source_tmp" <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${codename}
Components: stable
Architectures: ${arch}
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    run_privileged install -m 0755 -d /etc/apt/keyrings || return 1
    run_privileged install -m 0644 "$key_tmp" /etc/apt/keyrings/docker.asc || return 1
    run_privileged install -m 0644 "$source_tmp" /etc/apt/sources.list.d/docker.sources || return 1
    rm -f "$key_tmp" "$source_tmp"
    pkg_update || return 1
    pkg_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

install_docker() {
    [ "$UPDATE_ONLY" = true ] && return 0
    [ "$WITH_DOCKER" = true ] || {
        log_success "Docker installation not requested (use --with-docker)"
        return 0
    }

    if command -v docker &>/dev/null && [ "$FORCE_INSTALL" != true ]; then
        log_success "Docker is already installed"
        return 0
    fi

    log_info "Installing Docker Engine..."
    install_docker_apt
}

configure_docker() {
    [ "$UPDATE_ONLY" = true ] && return 0
    [ "$WITH_DOCKER" = true ] || return 0

    if command -v systemctl &>/dev/null; then
        run_privileged systemctl enable --now docker \
            || { log_error "Could not enable/start Docker"; return 1; }
    fi

    if [ "$DOCKER_GROUP" != true ]; then
        log_warning "The docker group grants root-equivalent access; it was not assigned"
        log_info "Use sudo, configure rootless Docker, or explicitly use --docker-group"
        return 0
    fi

    local target_user="${SUDO_USER:-${USER:-}}"
    [ -n "$target_user" ] || { log_error "Cannot determine user for docker group"; return 1; }
    if id -nG "$target_user" 2>/dev/null | grep -qw docker; then
        log_success "User '$target_user' is already in the docker group"
    else
        run_privileged usermod -aG docker "$target_user" || return 1
        log_warning "Added '$target_user' to the root-equivalent docker group; log out/in before use"
    fi
}

setup_docker() {
    install_docker || return 1
    configure_docker
}
