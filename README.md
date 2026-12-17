# Startup Scripts

Re-entrant setup scripts for a personal Ubuntu/Linux server and an Apple Silicon Mac. Linux defaults to the **server** profile. Docker, firewall activation, SSH server setup, SSH hardening, and client SSH key generation are explicit opt-ins.

## Recommended Linux Setup

Clone and inspect the repository before running it:

```bash
git clone https://github.com/ranjithn/startup.git
cd startup
bash linux_installer.sh --dry-run
bash linux_installer.sh
```

For a server that should accept SSH connections:

```bash
bash linux_installer.sh --enable-ssh
```

`--enable-ssh` installs and starts OpenSSH and enables fail2ban. It leaves firewall rules and SSH authentication settings alone. If a firewall already filters inbound traffic, allow the port your SSH server actually uses before relying on remote access.

To disable password and root login, first verify that you can log in with a key as a non-root user in a second session. Then run `bash linux_installer.sh --harden-sshd`. The installer requires a non-empty `authorized_keys` for the account running it and validates the sshd drop-in before reloading SSH. It cannot verify that your key login works.

### Linux options

| Option | Behavior |
|---|---|
| `--profile server` | Default. UTC/NTP, low-memory swap policy, and unattended security updates |
| `--profile workstation` | Package setup without changing timezone/swap or enabling unattended upgrades |
| `--enable-firewall` | Enable the distro firewall from a local or VM console without editing its rules |
| `--enable-ssh` | Install/enable OpenSSH and fail2ban without changing firewall rules or authentication |
| `--harden-sshd` | Disable root and password login after you have tested key-based access |
| `--with-docker` | Install Docker Engine from the correct official Debian/Ubuntu/Fedora/CentOS-family repository |
| `--docker-group` | Also install Docker and add the user to the root-equivalent `docker` group |
| `--generate-ssh-key` | Interactively create a passphrase-protected Ed25519 client key when one does not exist |
| `--force` | Reinstall/redeploy managed components; existing SSH identity keys are still preserved |
| `--update` | Update user plugins only; do not change packages or system policy |
| `--dry-run` | Print intended commands without changing the machine |

Docker is disabled by default. Without `--docker-group`, use `sudo docker` or configure rootless Docker. Docker-published ports can bypass UFW expectations, so bind published services deliberately.

## Linux Packages

The distro-aware baseline includes:

- `curl`, CA certificates, and OpenSSH client tools
- Vim, tmux, and zsh
- ripgrep, fd, bat, eza, fzf, and jq
- unzip and rsync
- ShellCheck and shfmt
- compiler/build tooling

Unavailable packages are reported and skipped individually. Debian/Ubuntu command names such as `fdfind` and `batcat` receive user-local `fd` and `bat` symlinks.

Git, GitHub CLI, and Git LFS are intentionally not installed on Linux. Git-backed Vim, tmux, Oh My Zsh, and Zsh plugin installation is skipped with a warning when Git is absent; the base packages and dotfiles still install.

Supported package families are apt (Ubuntu/Debian), dnf/yum (Fedora and CentOS-compatible distributions), and pacman (Arch). Ubuntu is the primary target.

## macOS

Apple Silicon only:

```bash
bash macos_installer.sh --dry-run
bash macos_installer.sh
```

The macOS flow bootstraps Homebrew, applies the root `Brewfile`, deploys the same shell/editor configuration, and applies Finder/Dock/keyboard defaults. Docker remains a manual choice on macOS.

## Remote Bootstrap

Executing mutable `master` content directly is convenient but less safe than cloning and reviewing it. If remote bootstrap is necessary, pin both the entry script and downloaded modules to the same commit:

```bash
REF='<full-commit-sha>'
curl -fsSL "https://raw.githubusercontent.com/ranjithn/startup/$REF/linux_installer.sh" \
  | GITHUB_REF="$REF" bash -s -- --dry-run --enable-ssh
```

Remove `--dry-run` only after reviewing the output. A branch or tag also works as `GITHUB_REF`, but a full commit SHA is immutable.

## System Policy

### Firewall

Neither profile activates a firewall by default. `--enable-firewall` activates UFW on Ubuntu/Debian/Arch or firewalld on Fedora/CentOS-family systems using its configured policy. The installer does not add or remove allow rules, change firewall defaults, or assume SSH uses port 22.

Run firewall activation from a local or VM console; the installer rejects it when it detects an SSH session. Before activating the firewall, configure any required inbound rules, including the actual SSH port and, for firewalld, the zone covering the interface. Verify remote access from a second session before leaving the console.

### Server profile

- Sets UTC and enables network time synchronization.
- Creates a 2 GiB swap file only below 2 GiB RAM, when no swap exists and the host is not a container.
- Enables unattended security updates on apt/dnf systems.
- Leaves systems with at least 2 GiB RAM to their distribution's swap/zram policy.

### SSH identities

Client key generation is never implicit and `--force` never rotates an identity. `--generate-ssh-key` uses Ed25519 with strengthened key derivation and prompts for a passphrase.

## Managed Dotfiles

Managed files are deployed atomically:

- `~/.vimrc`
- `~/.tmux.conf`
- `~/.zshrc`

Their hashes are stored under `${XDG_STATE_HOME:-~/.local/state}/startup`. Unchanged managed files automatically receive repository updates. Locally modified files are backed up to `~/.dotfiles_backup_<timestamp>/` before the managed version is installed. Failed downloads leave the active file untouched.

Use `~/.zshrc.local` for machine-specific shell configuration that should not be replaced.

## Editor and Shell Notes

- Vim uses vim-plug and the maintained canonical `vim-polyglot/vim-polyglot` repository.
- The archived `nerdtree-git-plugin` is no longer installed.
- Modern commands retain their real names; `cat`, `find`, and `grep` are not replaced with incompatible aliases.
- Locale configuration preserves a valid system locale and does not force `LC_ALL`.
- Tmux uses OSC 52 clipboard support; no X11 or Wayland clipboard packages are installed.
- Failure to run `chsh` only prints manual instructions; the installer never appends an unconditional `exec zsh` to `.bashrc`.

## Updating

```bash
bash linux_installer.sh --update
```

This updates Vim, tmux, Oh My Zsh, and Zsh plugins when their Git checkouts and Git itself are available. It cannot be combined with `--enable-firewall`, `--enable-ssh`, or `--harden-sshd`. Distribution package upgrades are left to the OS update policy.

## Testing

```bash
bash test/test_reentrant.sh
```

The test uses an isolated temporary `HOME`. It verifies dotfile deployment, package command wrappers, Docker distro mapping, Linux CLI exit statuses and policy opt-ins, and shell syntax. Linux installer smoke checks use command stubs and don't change the host's firewall or SSH configuration.

## Project Structure

```text
startup/
├── linux_installer.sh
├── macos_installer.sh
├── Brewfile
├── config/
│   ├── variables.sh
│   ├── packages.sh
│   ├── vim.sh
│   ├── tmux.sh
│   ├── zsh.sh
│   ├── docker.sh
│   ├── ssh.sh
│   ├── linux_hardening.sh
│   ├── brew.sh
│   └── macos_defaults.sh
├── dotfiles/
└── test/test_reentrant.sh
```

## License

MIT
