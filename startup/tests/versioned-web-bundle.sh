#!/usr/bin/env bash
# Two Trunk builds with identical paths and different snippet bytes must never
# resolve that import to the same browser cache entry.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
entry=web-b9bcbd892f232ec.js
wasm=web-b9bcbd892f232ec_bg.wasm
snippet=snippets/web-0123456789abcdef/inline0.js
for release in old new; do
    dist="$tmp/$release"
    mkdir -p "$dist/$(dirname "$snippet")"
    echo "export default '$release'" > "$dist/$snippet"
    echo "import './$snippet';" > "$dist/$entry"
    touch "$dist/$wasm"
    integrity=$(openssl dgst -sha384 -binary "$dist/$snippet" | openssl base64 -A)
    cat > "$dist/index.html" <<HTML
<link rel="modulepreload" href="/$snippet" integrity="sha384-$integrity">
<link rel="modulepreload" href="/$entry"><link rel="preload" href="/$wasm">
<script type="module">import init from '/$entry'; await init({ module_or_path: '/$wasm' });</script>
HTML
    sh "$repo/startup/version-web-bundle.sh" "$dist"
    url=$(sed -n 's/.*rel="modulepreload" href="\([^"]*inline0.js\)".*/\1/p' "$dist/index.html")
    entry_url=$(sed -n "s/.*import init from '\([^']*\)'.*/\1/p" "$dist/index.html")
    [[ "$url" == "${entry_url%/*}/$snippet" && -f "$dist$entry_url" ]]
    grep -Fq "import './$snippet';" "$dist$entry_url"
    grep -Fq "module_or_path: '${entry_url%/*}/$wasm'" "$dist/index.html"
    [[ -f "$dist${entry_url%/*}/$wasm" ]]
    [[ $(openssl dgst -sha384 -binary "$dist$url" | openssl base64 -A) == "$integrity" ]]
    if [[ "$release" == old ]]; then
        old_url=$url
    elif [[ "$old_url" == "$url" ]]; then
        echo "FAIL: changed snippet reused $url" >&2
        exit 1
    fi
done
echo "ok: upgrades give changed snippets new URLs and preserve module imports and integrity"
