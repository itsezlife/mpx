#!/bin/sh
# Chrome for test/web_test.dart and example/test/web_test.dart. Run as
# CHROME_EXECUTABLE.
#
# On Linux its microphone is a made-up one that beeps, and nobody is asked for
# it. On a Mac that device stops all sound of the browser, so the tests make a
# stream themselves there and never touch the real microphone.
microphone="--use-fake-device-for-media-stream --use-fake-ui-for-media-stream"
if [ "$(uname)" = Darwin ]; then microphone=; fi
for chrome in "$CHROME" \
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  "$(command -v google-chrome)" "$(command -v chromium)"; do
  if [ -x "$chrome" ]; then
    # shellcheck disable=SC2086
    exec "$chrome" $microphone \
      --autoplay-policy=no-user-gesture-required "$@"
  fi
done
echo "No Chrome found; set CHROME to its executable." >&2
exit 1
