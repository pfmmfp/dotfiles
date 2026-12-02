#!/usr/bin/env bash
# Install this repo's config into $HOME. Safe to re-run. Dotfiles
# bootstrappers run this automatically because of its filename.

set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
settings="$claude_dir/settings.json"
script_src="$repo_dir/claude/statusline.sh"
script_dst="$claude_dir/statusline.sh"

if ! command -v jq >/dev/null 2>&1; then
    echo "install.sh: jq is required (the status line parses the session JSON with it)" >&2
    echo "install.sh: apt-get install -y jq, or brew install jq, then re-run" >&2
    exit 1
fi

mkdir -p "$claude_dir"
chmod +x "$script_src"

# Don't silently drop a status line script that is already there.
if [ -e "$script_dst" ] && [ ! -L "$script_dst" ]; then
    mv "$script_dst" "$script_dst.bak"
    echo "install.sh: kept your existing script as $script_dst.bak"
fi

ln -sfn "$script_src" "$script_dst"
echo "install.sh: linked $script_dst -> $script_src"

[ -f "$settings" ] || echo '{}' >"$settings"

# Merge the statusLine key and leave every other setting untouched.
tmp=$(mktemp)
if jq --arg cmd "$script_dst" \
    '.statusLine = {type: "command", command: $cmd, padding: 0}' \
    "$settings" >"$tmp" 2>/dev/null; then
    cp "$settings" "$settings.bak"
    mv "$tmp" "$settings"
    echo "install.sh: set statusLine in $settings (previous copy: $settings.bak)"
else
    rm -f "$tmp"
    echo "install.sh: $settings is not valid JSON, so it was left alone" >&2
    echo "install.sh: fix it, then re-run" >&2
    exit 1
fi

echo "install.sh: done. Start Claude Code, or run /statusline in a running session."
