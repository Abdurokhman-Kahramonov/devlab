#!/usr/bin/env bash
# A pipeline in small: a chain of gates. A step that fails ends the script (set -e), so what comes after
# it never happens. Runs with a price in the file price.txt.
set -e

echo "test:   is the price a number?"
grep -qx '[0-9][0-9]*' price.txt

echo "build:  writing the price tag"
echo "Tea: $(cat price.txt) EUR" >tag.txt

echo "deploy: hanging the tag on the door"
cp tag.txt door.txt
cat door.txt
