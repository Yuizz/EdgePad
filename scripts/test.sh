#!/bin/zsh
# Runs the test suite.
set -e
cd "${0:A:h}/.."
swift test "$@"
