#!/bin/sh
# Chrome for test/web_test.dart: its pages may sound without a touch, which no
# test can give them. Run as CHROME_EXECUTABLE.
for chrome in "$CHROME" \
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  "$(command -v google-chrome)" "$(command -v chromium)"; do
  if [ -x "$chrome" ]; then
    exec "$chrome" --autoplay-policy=no-user-gesture-required "$@"
  fi
done
echo "No Chrome found; set CHROME to its executable." >&2
exit 1
