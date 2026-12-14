#!/bin/bash
# Keep all test installations under a fresh, private directory.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
scratch="$(mktemp -d "$PWD/.build/temporary-home.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
root="$scratch/Library/Application Support/Mirror Journal"
run_install() {
    HOME="$scratch" /bin/bash scripts/install.sh >/dev/null
}
run_install
cmp examples/config.example.json "$root/config.json"
test "$(stat -f %Lp "$root/config.json")" = 600
test "$(stat -f %Lp "$root/state")" = 700
for name in codex-writer antigravity-writer journal-admin; do
    cmp ".build/$name" "$root/bin/$name"
    codesign --verify --strict "$root/bin/$name"
done
echo "synthetic settings" > "$root/config.json"
echo "synthetic state" > "$root/state/paused"
run_install
test "$(cat "$root/config.json")" = "synthetic settings"
test "$(cat "$root/state/paused")" = "synthetic state"
mv "$root/config.json" "$scratch/private.json"
ln -s "$scratch/private.json" "$root/config.json"
if run_install 2>/dev/null; then
    echo "FAIL: symbolic link accepted" >&2
    exit 1
fi
test "$(cat "$scratch/private.json")" = "synthetic settings"
echo "PASS: temporary install, permissions, preserved settings and state, symlink refusal"
