#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

BUILD_DIR="$ROOT/dist"

mode="local"
package=0

for arg in "$@"; do
    case "$arg" in
        --local) mode="local" ;;
        --live) mode="live" ;;
        --package) package=1 ;;
        -h|--help)
            echo "Usage: $0 [--local|--live] [--package]"
            echo "  builds into $BUILD_DIR via vite (see .env / .env.live for the EBS base URL)"
            echo "  --local     build with .env (default)"
            echo "  --live      build with .env.live"
            echo "  --package   zip the build for Twitch's Asset Hosting; always uses --live"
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

echo "building ($mode)"

if [ "$mode" = "live" ]; then
    npm run build:live
else
    npm run build
fi

if [ "$package" -eq 1 ]; then
    zip_path="$ROOT/twitch-extension.zip"
    rm -f "$zip_path"

    win_build_dir="$(cygpath -w "$BUILD_DIR")"
    win_zip_path="$(cygpath -w "$zip_path")"

    powershell.exe -NoProfile -Command \
        "Compress-Archive -Path '$win_build_dir\*' -DestinationPath '$win_zip_path' -Force"

    echo "packaged: $zip_path"
fi

echo "build complete: $BUILD_DIR"
