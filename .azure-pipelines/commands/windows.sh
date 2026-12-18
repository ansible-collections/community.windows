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

start_capture() {
    local ctr=""
    for _ in $(seq 1 900); do
        ctr="$(docker ps -q --filter name=ansible-test-controller | head -n 1)"
        [ -n "${ctr}" ] && break
        sleep 1
    done
    [ -z "${ctr}" ] && return 0
    docker run -d --name ssh-capture --network "container:${ctr}" --cap-add NET_RAW --cap-add NET_ADMIN \
        -v ssh-capture:/capture docker.io/library/alpine:3 \
        sh -c 'apk add --no-cache tcpdump >/dev/null && exec tcpdump -i any -nn -U -w /capture/ssh.pcap tcp port 22'
}

dump_debug() {
    set +e
    local ctr
    ctr="$(docker ps -aq --filter name=ansible-test-controller | head -n 1)"
    if [ -n "${ctr}" ]; then
        echo "===== ssh client debug log (controller ${ctr}) ====="
        docker cp "${ctr}:/tmp/ssh-debug.log" /tmp/ssh-debug.log && cat /tmp/ssh-debug.log
    fi
    if docker ps -aq --filter name=ssh-capture | grep -q .; then
        echo "===== controller tcpdump (tcp port 22) ====="
        docker logs ssh-capture
        docker run --rm -v ssh-capture:/capture docker.io/library/alpine:3 \
            sh -c 'apk add --no-cache tcpdump >/dev/null && tcpdump -nn -tttt -r /capture/ssh.pcap'
    fi
    echo "===== end debug output ====="
}

docker rm -f ssh-capture >/dev/null 2>&1 || true
docker volume rm -f ssh-capture >/dev/null 2>&1 || true

start_capture &
capture_pid=$!

rc=0
# shellcheck disable=SC2086
ansible-test windows-integration --color -vvvv "${target}" ${COVERAGE:+"$COVERAGE"} ${UNSTABLE:+"$UNSTABLE"} \
    --controller "docker:default" \
    --docker-terminate success \
    --target "remote:windows/${version},connection=${connection}+${connection_setting},provider=${provider},powershell=${powershell}" \
    --remote-terminate success --remote-stage "${stage}" || rc=$?

kill "${capture_pid}" 2>/dev/null || true

if [ "${rc}" -ne 0 ]; then
    dump_debug
fi

docker rm -f ssh-capture >/dev/null 2>&1 || true
docker volume rm -f ssh-capture >/dev/null 2>&1 || true
exit "${rc}"
