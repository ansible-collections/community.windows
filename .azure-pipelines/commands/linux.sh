#!/usr/bin/env bash

set -o pipefail -eux

declare -a args
IFS='/:' read -ra args <<< "$1"

platform="${args[1]}"
version="${args[2]}"
group="${args[3]}"

stage="${S:-prod}"

# shellcheck disable=SC2086
ansible-test integration --color -v --retry-on-error "shippable/posix/group${group}/" ${COVERAGE:+"$COVERAGE"} ${UNSTABLE:+"$UNSTABLE"} \
    --controller "docker:default" \
    --target "remote:${platform}/${version},provider=aws" \
    --remote-terminate always --remote-stage "${stage}"
