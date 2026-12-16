#!/usr/bin/env bash
# Fine when the greeting is exactly this one.
test "$(./greet.sh Tea)" = "Hello Tea"
