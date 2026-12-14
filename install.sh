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

# gh is optional: without it the line just leaves out the PR status.
if ! command -v gh >/dev/null 2>&1; then
    echo "install.sh: gh not found, so the status line won't show PR status" >&2
    echo "install.sh: brew install gh (or see https://cli.github.com), then gh auth login" >&2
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
# refreshInterval re-runs the script every N seconds even when the session is
# idle, so a PR status fetched in the background shows up without waiting for
# the next message.
tmp=$(mktemp)
if jq --arg cmd "$script_dst" \
    '.statusLine = {type: "command", command: $cmd, padding: 0, refreshInterval: 20}' \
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

# Claude Code plugins, installed at user scope so every project gets them.
# Each entry is <marketplace source> <plugin>@<marketplace name>.
plugins=(
    "ChromeDevTools/chrome-devtools-mcp chrome-devtools-mcp@chrome-devtools-plugins"
)

# Called on the left of ||, where set -e is off, so every step checks itself.
install_plugin() {
    local source=$1 plugin_id=$2
    local marketplace=${plugin_id#*@}

    if claude plugin marketplace list --json | jq -e --arg name "$marketplace" \
        'any(.[]; .name == $name)' >/dev/null; then
        # A failed refresh keeps the copy already on disk, so warn and go on.
        claude plugin marketplace update "$marketplace" >/dev/null 2>&1 ||
            echo "install.sh: could not refresh marketplace $marketplace; using the copy on disk" >&2
    else
        claude plugin marketplace add "$source" >/dev/null || return 1
        echo "install.sh: added marketplace $marketplace ($source)"
    fi

    if claude plugin list --json | jq -e --arg id "$plugin_id" \
        'any(.[]; .id == $id and .scope == "user")' >/dev/null; then
        echo "install.sh: plugin $plugin_id already installed"
    else
        claude plugin install "$plugin_id" --scope user >/dev/null || return 1
        echo "install.sh: installed plugin $plugin_id"
    fi
}

if command -v claude >/dev/null 2>&1; then
    for entry in "${plugins[@]}"; do
        read -r source plugin_id <<<"$entry"
        install_plugin "$source" "$plugin_id" ||
            echo "install.sh: could not install $plugin_id; re-run once that's fixed" >&2
    done
else
    echo "install.sh: claude is not on PATH, so plugins were skipped; re-run after installing Claude Code" >&2
fi

echo "install.sh: done. Start Claude Code, or run /statusline in a running session."
