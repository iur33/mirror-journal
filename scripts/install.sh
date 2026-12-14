#!/bin/bash
# Local install only. Leave personal configuration and journal state intact.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root="$HOME/Library/Application Support/Mirror Journal"
for dir in "$root" "$root/bin" "$root/state"; do
    if [[ -L "$dir" || ( -e "$dir" && ( ! -d "$dir" || ! -O "$dir" ) ) ]]; then
        echo "Refusing untrusted directory" >&2
        exit 1
    fi
    mkdir -p "$dir"
    chmod 700 "$dir"
done
if [[ -L "$root/config.json" ]]; then
    echo "Refusing redirected settings" >&2
    exit 1
fi
if [[ ! -e "$root/config.json" ]]; then
    (set -C; cat examples/config.example.json > "$root/config.json")
    chmod 600 "$root/config.json"
    echo 'Created local config template. Replace the three placeholders before use.'
fi
for name in codex-writer antigravity-writer journal-admin; do
    codesign --verify --strict ".build/$name"
    if [[ -L "$root/bin/$name" || -d "$root/bin/$name" ]]; then
        echo "Refusing redirected executable" >&2
        exit 1
    fi
    install -m 700 ".build/$name" "$root/bin/.$name.new"
    mv -f "$root/bin/.$name.new" "$root/bin/$name"
done
echo 'Installed in ~/Library/Application Support/Mirror Journal/bin'
echo 'No network, key generation, or agent configuration performed.'
