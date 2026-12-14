#!/bin/sh
# Cache-bust: stamp the ?v= on every script/stylesheet link in www/*.html with
# the current time, so phones fetch the new JS/CSS instead of a cached copy.
# Run before committing any change to www/*.js or www/*.css.
cd "$(dirname "$0")/../www" || exit 1
v=$(date +%Y%m%d%H%M%S)
sed -i -E "s/\.(js|css)\?v=[0-9A-Za-z]+\"/.\1?v=$v\"/g" ./*.html
grep -ho '?v=[0-9]*' ./*.html | sort -u
