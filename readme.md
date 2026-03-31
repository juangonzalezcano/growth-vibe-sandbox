# Vibe Sandbox

A hardened OrbStack Linux machine for vibe coding with Claude Code. The sandbox runs as a dedicated `vibe` user with no access to the host Mac filesystem.

---

## Setup (run once, by you)

**1. Install OrbStack**

```bash
brew install --cask orbstack
```

Or download from [orbstack.dev](https://orbstack.dev/download).

**2. Optional: export your Git identity**

```bash
export VIBE_GIT_NAME="Adrian"
export VIBE_GIT_EMAIL="adrian.andreacchio@eucalyptus.vc"
```

If you skip these, the sandbox still sets up normally. Git config and SSH key
generation are skipped until you need GitHub later.

**3. Run the script**

```bash
chmod +x setup-vibe-sandbox.sh
./setup-vibe-sandbox.sh
```

If `vibe-sandbox` already exists, the script now asks whether to reuse and
refresh it in place or delete and recreate it from scratch.

**4. Optional later: add the SSH key to GitHub**

The script prints a public key during setup. You only need to add it if the user
will clone GitHub repos from inside the sandbox:
[https://github.com/settings/ssh/new](https://github.com/settings/ssh/new)

---

## First time (vibe does this once)

**1. Make the helper commands available**

```bash
source ~/.zshrc
```

**2. Set up the Claude MCPs from your Mac terminal**

```bash
vibe-mcps
```

This walks through:

- Notion MCP
- Meta Ads MCP

Meta setup will ask for:

- Meta app ID
- Meta app secret
- Meta auth scope

If the user does not know what Meta auth scope means, they should just press
Enter to use the recommended default.

**3. Enter the sandbox**

```bash
vibe
```

**4. Log in to Claude and start coding**

```bash
claude
```

**5. Optional later: connect GitHub and clone repos**

```bash
gh auth login
cd ~/projects
gh repo clone org/repo-name
cd repo-name
```

Choose: `GitHub.com` -> `SSH` -> `Login with browser`

---

## Daily use

```bash
vibe
cd ~/projects/repo-name
claude
```

> Always use `vibe` to enter the sandbox.

---

## VS Code (optional but recommended)

**1. Install the Remote - SSH extension**

```bash
code --install-extension ms-vscode-remote.remote-ssh
```

Or search `Remote - SSH` in the VS Code extensions panel.

**2. Connect to the sandbox**

- Open VS Code
- Hit `Cmd+Shift+P` → type `Remote-SSH: Connect to Host`
- Enter: `vibe@vibe-sandbox@orb`
- A new VS Code window will open inside the sandbox

**3. Open the projects folder**

`File > Open Folder` → `/home/vibe/projects`

> First connection takes ~60 seconds while VS Code installs its server component. Subsequent connections are instant.

---

## Copying files into the sandbox

Open Finder, navigate to `~/OrbStack/vibe-sandbox/home/vibe` and drag and drop files directly into the `projects` folder or anywhere inside the vibe home directory.
Favourite this directory in your Finder shortcuts.


Or use `orb push` from your Mac terminal:

```bash
# Single file
orb push -m vibe-sandbox /path/on/mac/file.txt /home/vibe/projects/file.txt

# Whole folder
orb push -m vibe-sandbox /path/on/mac/my-folder /home/vibe/projects/my-folder
```

---

## Resetting the sandbox

If something goes badly wrong, delete and recreate:

```bash
orb delete vibe-sandbox
./setup-vibe-sandbox.sh
```
