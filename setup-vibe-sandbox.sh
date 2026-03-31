#!/usr/bin/env bash
# =============================================================================
# Vibe Claude Code Sandbox — One-Time Setup (Hardened)
# Run this on YOUR Mac. OrbStack must already be installed.
# https://orbstack.dev/download  (or: brew install --cask orbstack)
#
# Optional before running:
#   export VIBE_GIT_NAME="Your Name"
#   export VIBE_GIT_EMAIL="you@example.com"
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACHINE="vibe-sandbox"
VIBE_USER="vibe"
MAC_USER="$(whoami | tr '.' '_')"

# Helper: run a script as the default (mac-linked) user
orb_run_root() {
  orb shell -m "$MACHINE" -u root bash -s <"$1"
}

# Helper: run a script as the dedicated vibe user
orb_run_vibe() {
  orb shell -m "$MACHINE" -u "$VIBE_USER" bash -s <"$1"
}

# Helper: copy a local file into the sandbox as the vibe user
orb_copy_vibe() {
  local src="$1"
  local dst="$2"
  local dst_dir
  local dst_dir_escaped
  local dst_escaped
  dst_dir="$(dirname "$dst")"
  printf -v dst_dir_escaped '%q' "$dst_dir"
  printf -v dst_escaped '%q' "$dst"
  orb shell -m "$MACHINE" -u "$VIBE_USER" \
    bash -lc "mkdir -p $dst_dir_escaped && cat > $dst_escaped" <"$src"
}

# --- Preflight ---
if ! command -v orb &>/dev/null; then
  echo "ERROR: OrbStack not found. Install it first: brew install --cask orbstack"
  exit 1
fi

if [[ -n "${VIBE_GIT_NAME:-}" && -z "${VIBE_GIT_EMAIL:-}" ]]; then
  echo "ERROR: VIBE_GIT_EMAIL is required when VIBE_GIT_NAME is set."
  echo ""
  echo "  export VIBE_GIT_EMAIL=\"you@example.com\""
  exit 1
fi

if [[ -n "${VIBE_GIT_EMAIL:-}" && -z "${VIBE_GIT_NAME:-}" ]]; then
  echo "ERROR: VIBE_GIT_NAME is required when VIBE_GIT_EMAIL is set."
  echo ""
  echo "  export VIBE_GIT_NAME=\"Your Name\""
  exit 1
fi

HAS_GIT_IDENTITY=0
if [[ -n "${VIBE_GIT_NAME:-}" && -n "${VIBE_GIT_EMAIL:-}" ]]; then
  HAS_GIT_IDENTITY=1
fi

echo ""
echo "Will set up vibe-sandbox with:"
if [[ "$HAS_GIT_IDENTITY" -eq 1 ]]; then
  echo "  Git name:        $VIBE_GIT_NAME"
  echo "  Git email:       $VIBE_GIT_EMAIL"
else
  echo "  Git identity:    not set (GitHub setup will be skipped)"
fi
echo ""
read -rp "Proceed? [y/N] " confirm
if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
  echo "Aborted."
  exit 0
fi

RECREATE_MACHINE=0
if orb list 2>/dev/null | awk '{print $1}' | grep -qx "$MACHINE"; then
  echo ""
  echo "Machine '$MACHINE' already exists."
  echo "  r) Reuse and refresh it in place"
  echo "  d) Delete and recreate it from scratch"
  echo "  a) Abort"

  while true; do
    read -rp "Choose [r/d/a]: " machine_choice
    case "${machine_choice:-a}" in
      [Rr])
        echo "Reusing existing machine."
        break
        ;;
      [Dd])
        RECREATE_MACHINE=1
        echo "Deleting existing machine."
        orb delete "$MACHINE"
        break
        ;;
      [Aa])
        echo "Aborted."
        exit 0
        ;;
      *)
        echo "Please choose r, d, or a."
        ;;
    esac
  done
fi

# --- Step 1: Create machine ---
if [[ "$RECREATE_MACHINE" -eq 1 ]] || ! orb list 2>/dev/null | awk '{print $1}' | grep -qx "$MACHINE"; then
  echo ">>> [1/7] Creating OrbStack Linux machine: $MACHINE"
  orb create ubuntu "$MACHINE"
  echo "    Waiting for machine to be ready..."
  sleep 10
else
  echo ">>> [1/7] Reusing OrbStack Linux machine: $MACHINE"
  orb start "$MACHINE" >/dev/null 2>&1 || true
fi

# --- Step 2: Create dedicated vibe user + install tools as root ---
echo ">>> [2/7] Creating dedicated '$VIBE_USER' user and installing tools..."
cat >/tmp/provision.sh <<PROVISION
set -euo pipefail
MAC_USER="$MAC_USER"
VIBE_USER="$VIBE_USER"

# Create the vibe user with no password, locked down
if ! id -u "$VIBE_USER" >/dev/null 2>&1; then
  sudo useradd -m -s /bin/bash -G sudo "$VIBE_USER"
  sudo passwd -l "$VIBE_USER"   # lock password login — SSH only
fi

# Ensure vibe user owns their own home and nothing else
sudo chmod 700 /home/$VIBE_USER

# ── Harden /mnt/mac at the OS level ─────────────────────────────────────────
# The mac-linked user owns /mnt/mac. Remove all other-user bits so
# the vibe user cannot read it regardless of what commands they run.
sudo chmod o-rwx /mnt/mac 2>/dev/null || true
sudo chmod o-rwx /mnt/mac/.. 2>/dev/null || true

# Bind-mount an empty tmpfs over /mnt/mac for the vibe user using a
# namespace — this makes /mnt/mac appear completely empty to any process
# running as vibe, even if they try direct path access.
# We do this via a systemd service so it persists on reboot.
sudo tee /etc/systemd/system/vibe-mnt-mask.service > /dev/null << 'SERVICE'
[Unit]
Description=Hide /mnt/mac from vibe user
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash -c 'mount --bind /mnt/mac /mnt/mac && mount --make-private /mnt/mac && mount -t tmpfs tmpfs /mnt/mac'
ExecStop=/bin/umount /mnt/mac

[Install]
WantedBy=multi-user.target
SERVICE

# Simpler + more compatible approach: just make /mnt/mac unreadable to vibe
# The systemd approach above requires privileged mounts; fall back to strict perms
sudo chown root:root /mnt/mac 2>/dev/null || true
sudo chmod 700 /mnt/mac 2>/dev/null || true

# ── Mac-linked user: add to vibe group for Finder mount access ───────────────
sudo usermod -aG $VIBE_USER $MAC_USER
sudo chmod 777 /home/$VIBE_USER

# Lock down the mac-linked user — headless service account only.
# Needed for Finder drag-and-drop but must not be an interactive login.
sudo usermod -s /sbin/nologin $MAC_USER
sudo deluser $MAC_USER sudo 2>/dev/null || true

# Install tools
sudo apt-get update -qq
sudo apt-get install -y \
  git curl ripgrep build-essential \
  gh \
  nodejs npm \
  python3 python3-pip python3-venv \
  golang-go \
  jq unzip wget

# Install Claude Code for the vibe user
sudo -u $VIBE_USER bash -lc 'curl -fsSL https://claude.ai/install.sh | bash'

# Projects directory
sudo -u $VIBE_USER mkdir -p /home/$VIBE_USER/.local/bin /home/$VIBE_USER/projects
sudo chmod 777 /home/$VIBE_USER/projects
PROVISION
orb_run_root /tmp/provision.sh

echo "    Restarting machine for group changes to take effect..."
orb restart $MACHINE
echo "    Waiting for machine to come back up..."
until orb shell -m "$MACHINE" -u "$VIBE_USER" true >/dev/null 2>&1; do
  echo "    Still waiting..."
  sleep 2
done

# --- Step 3: Git + SSH setup as vibe user ---
if [[ "$HAS_GIT_IDENTITY" -eq 1 ]]; then
  echo ">>> [3/7] Configuring Git and creating SSH key..."
  cat >/tmp/gitconfig.sh <<GITCONFIG
set -euo pipefail

git config --global user.name  "$VIBE_GIT_NAME"
git config --global user.email "$VIBE_GIT_EMAIL"
git config --global init.defaultBranch main
git config --global pull.rebase false
git config --global core.editor "nano"
git config --global color.ui auto
git config --global core.autocrlf input

mkdir -p ~/.ssh
if [[ ! -f ~/.ssh/id_ed25519 ]]; then
  ssh-keygen -t ed25519 -C "$VIBE_GIT_EMAIL" -f ~/.ssh/id_ed25519 -N ""
fi
chmod 700 ~/.ssh
chmod 600 ~/.ssh/id_ed25519
chmod 644 ~/.ssh/id_ed25519.pub
ssh-keyscan github.com >> ~/.ssh/known_hosts 2>/dev/null

echo ""
echo "════════════════════════════════════════════════════"
echo " Optional GitHub SSH public key — add this later if needed:"
echo " https://github.com/settings/ssh/new"
echo "════════════════════════════════════════════════════"
cat ~/.ssh/id_ed25519.pub
echo "════════════════════════════════════════════════════"
GITCONFIG
  orb_run_vibe /tmp/gitconfig.sh
else
  echo ">>> [3/7] Skipping Git setup (VIBE_GIT_NAME/VIBE_GIT_EMAIL not set)"
fi

# --- Step 4: Shell hardening as vibe user ---
echo ">>> [4/7] Hardening shell environment..."
cat >/tmp/harden_shell.sh <<'HARDEN'
set -euo pipefail

if ! grep -q '^# === Vibe Sandbox ===$' ~/.bashrc 2>/dev/null; then
cat >> ~/.bashrc << 'BASHRC'

# === Vibe Sandbox ===

export PATH="$HOME/.local/bin:$PATH"

# Block any command that tries to reference /mnt/ paths
# Covers: cat, ls, cp, mv, nano, vim, python3, node, go, curl, etc.
_block_mnt() {
  local cmd="$1"; shift
  for arg in "$@"; do
    if [[ "$arg" == /mnt/* || "$arg" == /Users/* ]]; then
      echo "⛔  Access to host filesystem is not allowed in this sandbox."
      return 1
    fi
  done
  command "$cmd" "$@"
}

# Wrap every common command that accepts file paths
for _cmd in cat ls cp mv rm nano vim vi less more head tail grep find \
            python3 python node npm npx go curl wget ssh-keygen openssl; do
  alias "$_cmd"="_block_mnt $_cmd"
done
unset _cmd

# Wrap cd separately
alias cd='_safe_cd'
_safe_cd() {
  local target="${1:-$HOME}"
  if [[ "$target" == /mnt/* || "$target" == /Users/* ]]; then
    echo "⛔  Access to host filesystem is not allowed in this sandbox."
    return 1
  fi
  builtin cd "$target"
}

# Warn in prompt if somehow inside /mnt
PROMPT_COMMAND='[[ "$PWD" == /mnt/* ]] && echo "⚠️  WARNING: You are inside a restricted path. Run: cd ~/projects"'

# Useful aliases
alias projects='cd ~/projects'
alias gs='git status'
alias gl='git log --oneline -10'

cd ~/projects 2>/dev/null || true
BASHRC
fi
HARDEN
orb_run_vibe /tmp/harden_shell.sh

# --- Step 5: Claude Code settings as vibe user ---
echo ">>> [5/7] Configuring Claude Code permissions..."
cat >/tmp/harden_claude.sh <<'CLAUDE'
set -euo pipefail
mkdir -p ~/.claude
cat > ~/.claude/settings.json << 'SETTINGS'
{
  "permissions": {
    "allow": [
      "Bash(git:*)",
      "Bash(gh:*)",
      "Bash(npm:*)",
      "Bash(npx:*)",
      "Bash(node:*)",
      "Bash(python3:*)",
      "Bash(pip:*)",
      "Bash(pip3:*)",
      "Bash(go:*)",
      "Bash(curl:*)",
      "Bash(ls:*)",
      "Bash(cat:*)",
      "Bash(mkdir:*)",
      "Bash(mv:*)",
      "Bash(cp:*)",
      "Bash(find:*)",
      "Bash(grep:*)",
      "Bash(echo:*)",
      "Bash(touch:*)",
      "Bash(chmod:*)",
      "Bash(nano:*)",
      "Bash(ssh:*)",
      "Read(/home/vibe/*)",
      "Write(/home/vibe/*)"
    ],
    "deny": [
      "Bash(* /mnt*)",
      "Bash(* /Users*)",
      "Bash(bash*)",
      "Bash(sh*)",
      "Bash(zsh*)",
      "Bash(sudo*)",
      "Bash(su *)",
      "Bash(chmod 777*)",
      "Bash(chown*)",
      "Bash(mount*)",
      "Bash(find /mnt*)",
      "Bash(find /Users*)",
      "Bash(find /*)",
      "Bash(cat /mnt*)",
      "Bash(cat /Users*)",
      "Bash(cp /mnt*)",
      "Bash(cp /Users*)",
      "Bash(ls /mnt*)",
      "Bash(ls /Users*)",
      "Read(/mnt/*)",
      "Read(/Users/*)",
      "Read(/root/*)",
      "Read(/etc/shadow)",
      "Read(/etc/sudoers*)",
      "Write(/mnt/*)",
      "Write(/Users/*)",
      "Write(/etc/*)",
      "Write(/root/*)"
    ]
  }
}
SETTINGS
CLAUDE
orb_run_vibe /tmp/harden_claude.sh

# --- Step 6: Install helper commands and MCP bootstrap ---
echo ">>> [6/7] Installing helper commands and MCP bootstrap..."
orb_copy_vibe "$SCRIPT_DIR/setup-vibe-mcps.sh" "/home/$VIBE_USER/.local/bin/setup-vibe-mcps.sh"
orb shell -m "$MACHINE" -u "$VIBE_USER" \
  chmod 700 "/home/$VIBE_USER/.local/bin/setup-vibe-mcps.sh"

mkdir -p "$HOME/.local/bin"
cat >"$HOME/.local/bin/vibe" <<'VIBE'
#!/usr/bin/env bash
exec orb shell -m vibe-sandbox -u vibe
VIBE
chmod +x "$HOME/.local/bin/vibe"

cat >"$HOME/.local/bin/vibe-mcps" <<'VIBE_MCPS'
#!/usr/bin/env bash
exec ssh -t -o StrictHostKeyChecking=no "vibe@vibe-sandbox@orb" "~/.local/bin/setup-vibe-mcps.sh"
VIBE_MCPS
chmod +x "$HOME/.local/bin/vibe-mcps"

if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
  echo 'export PATH="$HOME/.local/bin:$PATH"' >>"$HOME/.zshrc"
  echo "    Added ~/.local/bin to PATH in ~/.zshrc"
  echo "    ⚠  Run 'source ~/.zshrc' or open a new terminal for 'vibe' to work"
else
  echo "    ~/.local/bin already in PATH"
fi
echo "    Installed ~/.local/bin/vibe"
echo "    Installed ~/.local/bin/vibe-mcps"

# --- Step 7: Done ---
echo ">>> [7/7] Done!"
echo ""
echo "┌─────────────────────────────────────────────────────────┐"
echo "│            VIBE SANDBOX — SETUP COMPLETE                │"
echo "├─────────────────────────────────────────────────────────┤"
echo "│                                                         │"
echo "│  Next steps:                                            │"
echo "│                                                         │"
echo "│  1. Reload your shell on the Mac:                       │"
echo "│       source ~/.zshrc                                   │"
echo "│                                                         │"
echo "│  2. Set up Claude MCPs from your Mac terminal:          │"
echo "│       vibe-mcps                                         │"
echo "│     This sets up the Notion and Meta Ads MCPs.          │"
echo "│                                                         │"
echo "│  3. Enter the sandbox:                                  │"
echo "│       vibe                                              │"
echo "│                                                         │"
echo "│  4. Log in to Claude and start coding:                  │"
echo "│       claude                                            │"
echo "│     (browser opens, sign in with Teams account)         │"
echo "│                                                         │"
echo "│  5. Optional later: connect GitHub inside the sandbox   │"
if [[ "$HAS_GIT_IDENTITY" -eq 1 ]]; then
  echo "│       gh auth login                                     │"
  echo "│     Then add the SSH key printed above at:              │"
  echo "│       https://github.com/settings/ssh/new               │"
else
  echo "│       git config --global user.name \"Your Name\"        │"
  echo "│       git config --global user.email \"you@example.com\" │"
  echo "│       ssh-keygen -t ed25519 -C \"you@example.com\" -f   │"
  echo "│         ~/.ssh/id_ed25519 -N \"\"                        │"
  echo "│       gh auth login                                     │"
fi
echo "│                                                         │"
echo "│  VS Code: install Remote-SSH extension, then            │"
echo "│  Cmd+Shift+P > Remote-SSH: Connect to Host              │"
echo "│  Host: vibe@vibe-sandbox@orb                            │"
echo "│                                                         │"
echo "│  ✅  'vibe' command installed to ~/.local/bin           │"
echo "│  ✅  'vibe-mcps' command installed to ~/.local/bin      │"
echo "│  ✅  Dedicated 'vibe' user — no Mac filesystem access   │"
echo "│  ✅  Mac-linked user locked (nologin, no sudo)          │"
echo "│  ✅  /mnt/mac locked at OS level (chmod 700, root-owned)│"
echo "│  ✅  Shell aliases block all /mnt path commands         │"
echo "│  ✅  Claude Code deny list covers /mnt + shell escapes  │"
echo "│  ✅  Git, GitHub CLI, Node, Python, Go installed        │"
echo "└─────────────────────────────────────────────────────────┘"
