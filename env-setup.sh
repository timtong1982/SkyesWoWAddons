#!/bin/sh
# Environment setup for SkyesWoWAddons development (macOS; Linux apt
# fallback for Debian/Ubuntu). Installs everything needed so that:
#   - test deploy works        (deploy-test.sh / tools/deploy_test.py)
#   - build + validation works (build-validate.sh: locales, validate,
#                               luacheck, luac, icons/zips)
#   - VS Code formatting works (StyLua)
#
# Usage:
#   ./env-setup.sh            # check, install what's missing, verify
#   ./env-setup.sh --check    # only report what's missing, install nothing
#   ./env-setup.sh --yes      # non-interactive (also installs Homebrew)
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CHECK=0; YES=0
for a in "$@"; do
    case "$a" in
        --check) CHECK=1 ;;
        --yes|-y) YES=1 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

missing=""
note_missing() { missing="$missing $1"; echo "missing: $1"; }
have() { command -v "$1" >/dev/null 2>&1; }

echo "== checking tools"
have python3 || note_missing python3
if have python3; then
    python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)' \
        || note_missing "python>=3.9"
    python3 -c 'import PIL' 2>/dev/null || note_missing Pillow
fi
have luacheck || note_missing luacheck
{ have luac5.1 || have luac; } || note_missing luac5.1
have stylua || note_missing stylua

if [ -z "$missing" ]; then
    echo "all tools present"
elif [ "$CHECK" = 1 ]; then
    echo "missing:$missing"
    echo "run ./env-setup.sh to install"
    exit 1
else
    echo "installing:$missing"
    OS=$(uname -s)
    if [ "$OS" = "Darwin" ]; then
        if ! have brew; then
            if [ "$YES" = 1 ]; then
                /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
                # Apple Silicon / Intel brew locations
                [ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"
                [ -x /usr/local/bin/brew ] && eval "$(/usr/local/bin/brew shellenv)"
            else
                echo "Homebrew not found. Install it first (https://brew.sh)" >&2
                echo "or rerun with --yes to install it automatically." >&2
                exit 1
            fi
        fi
        # lua@5.1 is keg-only; luacheck pulls its own lua. StyLua for
        # VS Code format-on-save.
        brew install python@3.12 lua@5.1 luacheck stylua
        # Make luac5.1 discoverable for validate/build scripts
        LUA51="$(brew --prefix lua@5.1 2>/dev/null || true)"
        if [ -n "$LUA51" ] && [ -x "$LUA51/bin/luac" ] && ! have luac5.1; then
            mkdir -p "$HOME/.local/bin"
            ln -sf "$LUA51/bin/luac" "$HOME/.local/bin/luac5.1"
            ln -sf "$LUA51/bin/lua" "$HOME/.local/bin/lua5.1"
            case ":$PATH:" in
                *":$HOME/.local/bin:"*) ;;
                *) echo "note: add ~/.local/bin to PATH for luac5.1" ;;
            esac
            PATH="$HOME/.local/bin:$PATH"; export PATH
        fi
    elif have apt-get; then
        sudo apt-get update
        sudo apt-get install -y python3 python3-pip lua5.1 lua-check
        have stylua || echo "note: install StyLua via cargo/brew for formatting"
    else
        echo "unsupported OS/package manager; install manually:" >&2
        echo "  python3 >=3.9, Pillow, lua 5.1 (luac), luacheck, stylua" >&2
        exit 1
    fi
    python3 -m pip install --user --upgrade Pillow 2>/dev/null \
        || python3 -m pip install --upgrade Pillow
fi

echo "== versions"
python3 --version
python3 -c 'import PIL; print("Pillow", PIL.__version__)'
have luacheck && luacheck --version | head -1
{ have luac5.1 && luac5.1 -v; } || { have luac && luac -v; } || true
have stylua && stylua --version || true

echo "== smoke test: build + validation (incl. lint)"
exec "$ROOT/build-validate.sh" --require-lint
