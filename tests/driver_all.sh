#!/bin/sh
# Runs the driver checks and their fault-injection self-test. usage: tests/driver_all.sh path/to/bloodc
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
sh "$HERE/driver.sh" "$1"
sh "$HERE/driver_selftest.sh" "$1"
