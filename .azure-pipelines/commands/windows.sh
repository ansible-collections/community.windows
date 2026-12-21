#!/usr/bin/env bash

set -o pipefail -eux

declare -a args
IFS='/:' read -ra args <<< "$1"

version="${args[1]}"
connection="${args[2]}"
connection_setting="${args[3]}"
powershell="${args[4]}"

if [ "${#args[0]}" -gt 5 ]; then
    target="shippable/windows/group${args[5]}/"
else
    target="shippable/windows/"
fi

stage="${S:-prod}"
provider="${P:-default}"

# shellcheck disable=SC2086
if ! ansible-test windows-integration --color -vvvv --display-traceback always "${target}" ${COVERAGE:+"$COVERAGE"} ${UNSTABLE:+"$UNSTABLE"} \
    --controller "docker:default" \
    --target "remote:windows/${version},connection=${connection}+${connection_setting},provider=${provider},powershell=${powershell}" \
    --remote-terminate success --remote-stage "${stage}"; then
    diag="${PWD}/tests/output/ssh_debug"
    if [ -f "${diag}/inventory.winrm" ]; then
        bash "${diag}/probe.sh" || true
        ansible-test windows-integration --color -vvv --display-traceback always ssh_reset_collect \
            --controller "docker:default" \
            --target "inventory:${diag}/inventory.winrm" || true
    fi
    exit 1
fi
