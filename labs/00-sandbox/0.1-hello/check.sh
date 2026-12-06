#!/usr/bin/env bash
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

FILE=/home/learner/hello.txt

check "hello.txt exists in learner's home folder" "test -f $FILE"
check "hello.txt contains exactly 'hello devlab'"  "test \"\$(cat $FILE)\" = 'hello devlab'"
check "hello.txt is owned by learner"              "test \"\$(stat -c %U $FILE)\" = learner"
finish
