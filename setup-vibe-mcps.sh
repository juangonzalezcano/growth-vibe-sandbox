#!/usr/bin/env bash

set -euo pipefail

CLAUDE_SCOPE="user"
NOTION_URL="https://mcp.notion.com/mcp"
META_ENV_FILE="$HOME/.meta-ads-armavita.env"
META_LAUNCHER="$HOME/.local/bin/armavita-meta-ads-mcp-launcher.sh"
DEFAULT_META_SCOPE="business_management,ads_read,ads_management,public_profile,pages_show_list,pages_read_engagement"

ask_yes_no() {
  local prompt="$1"
  local default="${2:-Y}"
  local suffix reply

  if [[ "$default" == "Y" ]]; then
    suffix="[Y/n]"
  else
    suffix="[y/N]"
  fi

  read -r -p "$prompt $suffix " reply
  reply="${reply:-$default}"

  case "$reply" in
    [Yy]|[Yy][Ee][Ss]) return 0 ;;
    [Nn]|[Nn][Oo]) return 1 ;;
    *) ask_yes_no "$prompt" "$default" ;;
  esac
}

prompt_value() {
  local var_name="$1"
  local prompt="$2"
  local default="${3:-}"
  local value

  if [[ -n "$default" ]]; then
    read -r -p "$prompt [$default]: " value
    value="${value:-$default}"
  else
    read -r -p "$prompt: " value
  fi

  printf -v "$var_name" '%s' "$value"
}

prompt_secret() {
  local var_name="$1"
  local prompt="$2"
  local value

  read -r -s -p "$prompt: " value
  echo
  printf -v "$var_name" '%s' "$value"
}

current_mcp_details() {
  local name="$1"
  claude mcp get "$name" 2>/dev/null || true
}

ensure_http_mcp() {
  local name="$1"
  local url="$2"
  local current

  current="$(current_mcp_details "$name")"
  if [[ "$current" == *"Scope: User config"* ]] \
    && [[ "$current" == *"Type: http"* ]] \
    && [[ "$current" == *"URL: $url"* ]]; then
    echo "$name is already registered."
    return
  fi

  claude mcp remove -s "$CLAUDE_SCOPE" "$name" >/dev/null 2>&1 || true
  claude mcp add -s "$CLAUDE_SCOPE" --transport http "$name" "$url"
}

ensure_stdio_mcp() {
  local name="$1"
  local command_path="$2"
  local current

  current="$(current_mcp_details "$name")"
  if [[ "$current" == *"Scope: User config"* ]] \
    && [[ "$current" == *"Type: stdio"* ]] \
    && [[ "$current" == *"Command: $command_path"* ]]; then
    echo "$name is already registered."
    return
  fi

  claude mcp remove -s "$CLAUDE_SCOPE" "$name" >/dev/null 2>&1 || true
  claude mcp add -s "$CLAUDE_SCOPE" "$name" -- "$command_path"
}

install_uv_if_missing() {
  if command -v uv >/dev/null 2>&1; then
    return
  fi

  echo
  echo ">>> Installing uv"
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
}

setup_notion() {
  echo
  echo ">>> Notion MCP"
  echo "Claude may ask you to finish a browser login while adding the Notion MCP."
  ensure_http_mcp "notion" "$NOTION_URL"
}

setup_meta() {
  local meta_app_id meta_app_secret meta_auth_scope

  echo
  echo ">>> Meta Ads MCP"
  install_uv_if_missing

  if ! command -v armavita-meta-ads-mcp >/dev/null 2>&1; then
    echo "Installing the Meta Ads MCP..."
    uv tool install --from git+https://github.com/EfrainTorres/armavita-meta-ads-mcp.git armavita-meta-ads-mcp
  fi

  if [[ -f "$META_ENV_FILE" ]] && ask_yes_no "Reuse the existing Meta Ads config?" "Y"; then
    echo "Keeping the existing Meta Ads config."
  else
    prompt_value meta_app_id "Meta app ID"
    prompt_secret meta_app_secret "Meta app secret"
    echo "If you do not know what 'scope' means, just press Enter to use the recommended default."
    prompt_value meta_auth_scope "Meta auth scope (leave blank for the recommended default)" "$DEFAULT_META_SCOPE"

    {
      printf 'export META_APP_ID=%q\n' "$meta_app_id"
      printf 'export META_APP_SECRET=%q\n' "$meta_app_secret"
      printf 'export META_AUTH_SCOPE=%q\n' "$meta_auth_scope"
    } >"$META_ENV_FILE"
    chmod 600 "$META_ENV_FILE"
  fi

  cat >"$META_LAUNCHER" <<'META_LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="$HOME/.meta-ads-armavita.env"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE. Run setup-vibe-mcps.sh again." >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

exec armavita-meta-ads-mcp "$@"
META_LAUNCHER
  chmod 700 "$META_LAUNCHER"

  ensure_stdio_mcp "armavita-meta-ads" "$META_LAUNCHER"

  if ask_yes_no "Run the Meta browser login now?" "Y"; then
    echo "A browser window should open for Meta login."
    "$META_LAUNCHER" --login
  fi
}

echo "This will configure Claude MCPs for:"
echo "  - Notion"
echo "  - Meta Ads"
echo

if ask_yes_no "Set up Notion now?" "Y"; then
  setup_notion
fi

if ask_yes_no "Set up Meta Ads now?" "Y"; then
  setup_meta
fi

echo
echo "Current Claude MCPs:"
claude mcp list
