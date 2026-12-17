#!/bin/bash
# Optional Docker Engine installation. Disabled unless --with-docker is used.

# Only archive the single Ubuntu entry written by the old startup installer.
_docker_apt_is_legacy_list() {
    awk '
        /^[[:space:]]*(#|$)/ { next }
        /^deb \[arch=[a-z0-9-]+ signed-by=\/etc\/apt\/keyrings\/docker\.gpg\] https:\/\/download\.docker\.com\/linux\/ubuntu [a-z0-9.-]+ stable$/ {
            matches++
            next
        }
        { unexpected = 1 }
        END { exit (unexpected || matches != 1) }
    ' "$1"
}

_configure_docker_apt_repo() {
    local apt_dir=$1 key_tmp=$2 source_tmp=$3
    local sources_dir="$apt_dir/sources.list.d"
    local legacy="$sources_dir/docker.list" dest="$sources_dir/docker.sources"
    local staged backup="" migrate=false

    if [ -e "$legacy" ] || [ -L "$legacy" ]; then
        if [ ! -f "$legacy" ] || [ -L "$legacy" ] || ! _docker_apt_is_legacy_list "$legacy"; then
            log_error "Unrecognized $legacy; review it for conflicting Docker entries before rerunning"
            return 1
        fi
        migrate=true
    fi
    if [ -d "$dest" ]; then
        log_error "Cannot install Docker's APT source: $dest is a directory"
        return 1
    fi

    run_privileged install -m 0755 -d "$apt_dir/keyrings" || return 1
    run_privileged install -m 0644 "$key_tmp" "$apt_dir/keyrings/docker.asc" || return 1
    staged=$(run_privileged mktemp "$sources_dir/.startup-docker.sources.XXXXXX") || return 1
    if ! run_privileged install -m 0644 "$source_tmp" "$staged"; then
        run_privileged rm -f "$staged"
        return 1
    fi

    if [ "$migrate" = true ]; then
        # Keep a backup in the same directory under a name APT will ignore.
        backup=$(run_privileged mktemp "$sources_dir/.startup-docker.list.XXXXXX") || {
            run_privileged rm -f "$staged"
            return 1
        }
        if ! run_privileged mv -f "$legacy" "$backup"; then
            run_privileged rm -f "$staged" "$backup"
            return 1
        fi
    fi

    if ! run_privileged mv -f "$staged" "$dest"; then
        run_privileged rm -f "$staged"
        if [ -n "$backup" ] && ! run_privileged mv -f "$backup" "$legacy"; then
            log_error "Could not restore the original Docker APT source; backup remains at $backup"
        fi
        return 1
    fi
    if [ -n "$backup" ]; then
        log_info "Archived the old Docker APT source at $backup"
    fi
}

install_docker_apt() {
    local codename=${UBUNTU_RELEASE_CODENAME:-} arch key_tmp source_tmp
    [ -n "$codename" ] || { log_error "Cannot determine Ubuntu release codename for Docker"; return 1; }
    arch=$(dpkg --print-architecture) || return 1

    if [ "$DRY_RUN" = true ]; then
        log_dryrun "Would configure Docker's official Ubuntu repository for $codename/$arch"
        log_dryrun "Would archive docker.list if it matches the old installer format"
        pkg_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
        return
    fi

    # The package baseline provides curl and CA certificates. Configure the
    # source before running APT, which may already see conflicting entries.
    key_tmp=$(mktemp) || return 1
    source_tmp=$(mktemp) || { rm -f "$key_tmp"; return 1; }
    if ! curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$key_tmp"; then
        rm -f "$key_tmp" "$source_tmp"
        log_error "Failed to download Docker repository key"
        return 1
    fi
    cat >"$source_tmp" <<EOF || { rm -f "$key_tmp" "$source_tmp"; return 1; }
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${codename}
Components: stable
Architectures: ${arch}
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    if ! _configure_docker_apt_repo /etc/apt "$key_tmp" "$source_tmp"; then
        rm -f "$key_tmp" "$source_tmp"
        return 1
    fi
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
