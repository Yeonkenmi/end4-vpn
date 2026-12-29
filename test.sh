#!/usr/bin/env bash
# Runs every check. Use it before each push.
#
#   unit           helper/src (mod tests)
#   integration    helper/tests/inspect.rs, helper/tests/cli.rs
#   security       helper/tests/security.rs, secrets_never_reach_the_output, leak check below
#   performance    helper/tests/performance.rs, many_helpers_can_run_at_once
#   compatibility  Windows line endings, BOM, UTF-16, non-English text
#   functional UI, usability, accessibility
#                  prototype/overlay/VpnUiTest.qml, in the current theme and a light one
#
#   system         helper/tests/network_manager.rs, against a real NetworkManager in a sandbox
#
# Not covered yet: end-to-end and acceptance tests against a real VPN server. The dialog still
# uses fake data.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
failed=0

report() { # name, exit status, log
    if [ "$2" -eq 0 ]; then
        echo "ok      $1"
    else
        echo "FAILED  $1"
        tail -n 40 "$3" | sed 's/^/        /'
        failed=1
    fi
}

helper() {
    cd helper && cargo fmt --check && cargo clippy --quiet --all-targets --locked -- -D warnings && cargo test --quiet --locked &&
        tests/sandbox.sh cargo test --quiet --offline --locked --test network_manager -- --ignored --test-threads=1
}

leaks() {
    ! git ls-files | grep -E '\.(ovpn|conf|key|pem|p12)$' &&
        ! git grep -nE 'BEGIN ([A-Z]+ )*PRIVATE KEY|PrivateKey *= *[A-Za-z0-9+/]{43}='
}

ui() {
    local log
    log=$(VPN_TEST=1 timeout 60 prototype/run.sh 2>&1)
    grep -oE '(PASS|FAIL|DONE) .*' <<<"$log"
    grep -q 'DONE failures=0$' <<<"$log" && return 0
    tail -n 15 <<<"$log"
    return 1
}

helper >"$logs/helper" 2>&1 & helper_job=$!
leaks >"$logs/leaks" 2>&1 & leaks_job=$!
if command -v qs >/dev/null && command -v xvfb-run >/dev/null; then
    ui >"$logs/ui" 2>&1 & ui_job=$!
    COLORS=$PWD/prototype/themes/light.json ui >"$logs/ui-light" 2>&1 & light_job=$!
fi

wait "$helper_job"; report "helper: format, lint, unit, integration, security, performance, system" $? "$logs/helper"
wait "$leaks_job"; report "no VPN configs or private keys in git" $? "$logs/leaks"
if [ -n "${ui_job:-}" ]; then
    wait "$ui_job"; report "dialog: current theme" $? "$logs/ui"
    wait "$light_job"; report "dialog: light theme" $? "$logs/ui-light"
else
    echo "FAILED  dialog: needs quickshell (qs) and xvfb-run"
    failed=1
fi

[ "$failed" -eq 0 ] && echo "All checks passed." || echo "Do not push yet."
exit "$failed"
