#!/bin/sh
# Cache-bust: stamp the ?v= on every script, stylesheet and page link in
# www/*.html, and the launch page's hidden v field (sent on to play.html,
# chart.html and drill.html), with the current time, so phones fetch the new
# files instead of cached copies.  Run before committing any change to www/.
cd "$(dirname "$0")/../www" || exit 1
v=$(date +%Y%m%d%H%M%S)
sed -i -E "s/\.(js|css|html|pdf)\?v=[0-9A-Za-z]+\"/.\1?v=$v\"/g; s/(name=\"v\" value=\")[0-9]+/\1$v/" ./*.html
grep -ho '?v=[0-9]*' ./*.html | sort -u
