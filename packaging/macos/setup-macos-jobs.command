#!/bin/sh
# Builds the macOS VM that macOS jobs run in. It downloads macOS from Apple, so it
# takes a long while and needs about 30 GB free.
echo 'Good Runner is preparing macOS for jobs. Keep this window open.'
if "$HOME/.local/share/good-runner/bin/good-runner" macos setup; then
  echo 'macOS jobs are ready. Choose which repos may use them on goodrunner.dev.'
else
  echo 'macOS setup did not finish. The message above says why. You can run it again'
  echo 'from "Set up Good Runner".'
fi
printf 'Press Enter to close. '
read -r _
