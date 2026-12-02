#!/bin/sh
# Trunk includes SHA-384 digests in index.html, but wasm-bindgen's relative
# snippet filenames can stay the same when their contents change. Move the
# module tree together so preloads and actual imports share versioned URLs.
set -eu
cd "$1"
digest=$(sha256sum index.html)
bundle="bundles/${digest%% *}"
mkdir -p "$bundle"
mv web-*.js web-*_bg.wasm snippets "$bundle/"
sed -E "s@(['\"])/(web-[0-9a-f]+(_bg)?\.(js|wasm)|snippets/)@\1/$bundle/\2@g" index.html > index.versioned.html
mv index.versioned.html index.html
