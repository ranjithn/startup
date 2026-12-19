# Startup Scripts

Re-entrant setup scripts for Ubuntu servers and workstations and Apple Silicon Macs. The Ubuntu installer defaults to the **server** profile. Docker, firewall activation, SSH server setup, SSH hardening, and client SSH key generation are explicit opt-ins.

## Linux Quick Start (Recommended)

**Ubuntu only.** The installer exits on other Linux distributions before installing anything. Run it as your login user, not with `sudo`. No Git clone is required. Add `--dry-run` at the end of either command to preview the changes.

### Server (VPS or headless machine)

Installs development tools and dotfiles, sets UTC, configures swap on low-memory hosts, and enables unattended security updates.

```bash
curl -fsSL https://raw.githubusercontent.com/ranjithn/startup/HEAD/linux_installer.sh \
  | GITHUB_REF=HEAD bash -s -- --profile server
```

### Workstation (desktop or laptop)

Installs the same development tools and dotfiles without changing the timezone, swap, or unattended update policy.

```bash
curl -fsSL https://raw.githubusercontent.com/ranjithn/startup/HEAD/linux_installer.sh \
  | GITHUB_REF=HEAD bash -s -- --profile workstation
```

### Optional SSH setup

Neither profile configures an SSH server or activates a firewall by default. Add `--enable-ssh` to your install command if you want the installer to set up SSH. It installs and starts OpenSSH and enables fail2ban. It leaves firewall rules and SSH authentication settings alone. If a firewall already filters inbound traffic, allow the port your SSH server actually uses before relying on remote access.

To disable password and root login, first verify that you can log in with a key as a non-root user in a second session. Then rerun your install command with `--harden-sshd`. The installer requires a non-empty `authorized_keys` for the account running it and validates the sshd drop-in before reloading SSH. It cannot verify that your key login works.

### Linux options

| Option | Behavior |
|---|---|
| `--profile server` | Default. UTC/NTP, low-memory swap policy, and unattended security updates |
| `--profile workstation` | Package setup without changing timezone/swap or enabling unattended upgrades |
| `--enable-firewall` | Enable UFW from a local or VM console without editing its rules |
| `--enable-ssh` | Install/enable OpenSSH and fail2ban without changing firewall rules or authentication |
| `--harden-sshd` | Disable root and password login after you have tested key-based access |
| `--with-docker` | Install Docker Engine from Docker’s official Ubuntu APT repository |
| `--docker-group` | Also install Docker and add the user to the root-equivalent `docker` group |
| `--generate-ssh-key` | Interactively create a passphrase-protected Ed25519 client key when one does not exist |
| `--force` | Reinstall/redeploy managed components; existing SSH identity keys are still preserved |
| `--update` | Update user plugins only; do not change packages or system policy |
| `--dry-run` | Print intended commands without changing the machine |

Docker is disabled by default. Without `--docker-group`, use `sudo docker` or configure rootless Docker. Docker-published ports can bypass UFW expectations, so bind published services deliberately.

When configuring Docker on Ubuntu, the installer archives the previous startup-managed `docker.list` as a hidden `.startup-docker.list.*` backup before activating `docker.sources`. It stops rather than moving a customized `docker.list`. If Docker is already installed, use `--with-docker --force` to rerun its setup.

## Ubuntu Packages

The baseline includes:

- `curl`, CA certificates, and OpenSSH client tools
- Vim, tmux, and zsh
- ripgrep, fd, bat, eza, fzf, and jq
- unzip and rsync
- ShellCheck and shfmt
- compiler/build tooling

Unavailable packages are reported and skipped individually. Ubuntu command names such as `fdfind` and `batcat` receive user-local `fd` and `bat` symlinks.

Git, GitHub CLI, and Git LFS are intentionally not installed on Linux. Git-backed Vim, tmux, Oh My Zsh, and Zsh plugin installation is skipped with a warning when Git is absent; the base packages and dotfiles still install.

## macOS

Apple Silicon only:

```bash
curl -fsSL https://raw.githubusercontent.com/ranjithn/startup/HEAD/macos_installer.sh | GITHUB_REF=HEAD bash
```

The macOS flow bootstraps Homebrew, applies the root `Brewfile`, deploys the same shell/editor configuration, and applies Finder/Dock/keyboard defaults. Docker remains a manual choice on macOS.

## Pinning the Installer

The examples above follow the repository’s default branch. To pin a specific revision, use the same full commit SHA for the entry script and its modules.

```bash
REF='<full-commit-sha>'
curl -fsSL "https://raw.githubusercontent.com/ranjithn/startup/$REF/linux_installer.sh" \
  | GITHUB_REF="$REF" bash -s -- --profile server --dry-run
```

If you already have a local copy, you can also run `bash linux_installer.sh --profile server` from that directory.

## System Policy

### Firewall

Neither profile activates a firewall by default. `--enable-firewall` activates UFW using its configured policy. The installer does not add or remove allow rules, change firewall defaults, or assume SSH uses port 22.

Run firewall activation from a local or VM console; the installer rejects it when it detects an SSH session. Before activating UFW, configure any required inbound rules, including the actual SSH port. Verify remote access from a second session before leaving the console.

### Server profile

- Sets UTC and enables network time synchronization.
- Creates a 2 GiB swap file only below 2 GiB RAM, when no swap exists and the host is not a container.
- Enables unattended security updates through Ubuntu's `unattended-upgrades`.
- Leaves swap and zram unchanged on systems with at least 2 GiB RAM.

### SSH identities

Client key generation is never implicit and `--force` never rotates an identity. `--generate-ssh-key` uses Ed25519 with strengthened key derivation and prompts for a passphrase.

## Managed Dotfiles

Managed files are deployed atomically:

- `~/.vimrc`
- `~/.tmux.conf`
- `~/.zshrc`

Their hashes are stored under `${XDG_STATE_HOME:-~/.local/state}/startup`. Unchanged managed files automatically receive repository updates. Locally modified files are backed up to `~/.dotfiles_backup_<timestamp>/` before the managed version is installed. If staging the new file or backing up the current file fails, the current file is left untouched.

Use `~/.zshrc.local` for machine-specific shell configuration that should not be replaced.

## Editor and Shell Notes

- Vim uses vim-plug and the maintained canonical `vim-polyglot/vim-polyglot` repository.
- The archived `nerdtree-git-plugin` is no longer installed.
- Modern commands retain their real names; `cat`, `find`, and `grep` are not replaced with incompatible aliases.
- Locale configuration preserves a valid system locale and does not force `LC_ALL`.
- Tmux uses OSC 52 clipboard support; no X11 or Wayland clipboard packages are installed.
- On Ubuntu, the installer checks your account’s login shell and uses `sudo` when needed to set Zsh for your account. Log out and back in after a change. If `chsh` fails, the installer prints manual instructions rather than editing `.bashrc` to launch Zsh.

## Updating

```bash
bash linux_installer.sh --update
```

This updates Vim, tmux, Oh My Zsh, and Zsh plugins when their Git checkouts and Git itself are available. It cannot be combined with `--enable-firewall`, `--enable-ssh`, or `--harden-sshd`. Distribution package upgrades are left to the OS update policy.

## Testing

```bash
bash test/test_reentrant.sh
```

The test uses an isolated temporary `HOME`. It checks dotfile deployment and backup failures, package command wrappers, login-shell changes, Ubuntu Docker repository setup and migration, CLI exit statuses, and shell syntax. It previews both profiles on Ubuntu and checks for rejection on other hosts. Command stubs keep the firewall and SSH configuration untouched.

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
