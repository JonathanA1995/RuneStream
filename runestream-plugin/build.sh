#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

LIVE_RELAY="https://runestream.net"
LOCAL_RELAY="http://localhost:8080"
PLUGIN_NAME="runestream"
DEV_PLUGINS_DIR="/c/ProgramData/Jagex/RuneScape-BETA/dev_plugins"
BUILD_DIR="$DEV_PLUGINS_DIR/$PLUGIN_NAME"

mode="local"
package=0

for arg in "$@"; do
    case "$arg" in
        --local) mode="local" ;;
        --live) mode="live" ;;
        --package) package=1 ;;
        -h|--help)
            echo "Usage: $0 [--local|--live] [--package]"
            echo "  builds into $BUILD_DIR"
            echo "  --local     point plugin.json at $LOCAL_RELAY (default)"
            echo "  --live      point plugin.json at $LIVE_RELAY"
            echo "  --package   zip the build for mod.io; always uses the live relay"
            exit 0
            ;;
        *)
            echo "Unknown flag: $arg" >&2
            echo "Usage: $0 [--local|--live] [--package]" >&2
            exit 1
            ;;
    esac
done

if [ "$package" -eq 1 ] && [ "$mode" = "local" ]; then
    mode="live"
fi

relay_url="$LOCAL_RELAY"
if [ "$mode" = "live" ]; then
    relay_url="$LIVE_RELAY"
fi

echo "building ($mode, relay=$relay_url)"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

cp main.lua "$BUILD_DIR/main.lua"
cp plugin.json "$BUILD_DIR/plugin.json"
cp -r core "$BUILD_DIR/core"
cp -r modules "$BUILD_DIR/modules"
if [ -d resources ]; then
    cp -r resources "$BUILD_DIR/resources"
fi

python "$ROOT/../extras/icon-generator/scripts/generate_twitch_asset_index.py" "$BUILD_DIR/modules/twitch_asset_index.lua"

sed -i -E "s#\"relay\": *\"[^\"]*\"#\"relay\": \"$relay_url\"#" "$BUILD_DIR/plugin.json"

extract_requires() {
    grep -ohE '"zyklib[a-zA-Z0-9_/]*"' "$@" 2>/dev/null | tr -d '"' | sort -u
}

declare -A seen
queue=()

while IFS= read -r req; do
    [ -n "$req" ] && queue+=("$req")
done < <(extract_requires main.lua core/*.lua modules/*.lua)

while [ "${#queue[@]}" -gt 0 ]; do
    name="${queue[0]}"
    queue=("${queue[@]:1}")

    if [ -n "${seen[$name]:-}" ]; then
        continue
    fi
    seen[$name]=1

    file="$name.lua"
    if [ ! -f "$file" ]; then
        echo "warning: $file (required as \"$name\") not found, skipping" >&2
        continue
    fi

    while IFS= read -r req; do
        [ -n "$req" ] && queue+=("$req")
    done < <(extract_requires "$file")
done

for name in "${!seen[@]}"; do
    src="$name.lua"
    dest="$BUILD_DIR/$src"
    mkdir -p "$(dirname "$dest")"
    cp "$src" "$dest"
done

echo "zyklib files included: ${#seen[@]}"

if [ "$package" -eq 1 ]; then
    zip_path="$ROOT/$PLUGIN_NAME.zip"
    rm -f "$zip_path"

    win_build_dir="$(cygpath -w "$BUILD_DIR")"
    win_zip_path="$(cygpath -w "$zip_path")"

    powershell.exe -NoProfile -Command \
        "Compress-Archive -Path '$win_build_dir\*' -DestinationPath '$win_zip_path' -Force"

    echo "packaged: $zip_path"
fi

echo "build complete: $BUILD_DIR"
