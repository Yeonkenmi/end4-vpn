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
#   end-to-end     prototype/overlay/VpnSystemTest.qml: dialog, service, helper, NetworkManager
#   installer      installer/test.sh, on copies of the installed end4
#   acceptance     prototype/overlay/VpnSidebarTest.qml: end4's own sidebar after install.sh
#
# Not covered: a real VPN server and the real file picker window. Try those by hand.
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
    cd helper && cargo fmt --check && cargo clippy --quiet --all-targets --locked -- -D warnings && cargo test --quiet --locked
}

system() {
    cd helper && tests/sandbox.sh cargo test --quiet --offline --locked --test network_manager -- --ignored --test-threads=1
}

leaks() {
    ! git ls-files | grep -E '\.(ovpn|conf|key|pem|p12)$' &&
        ! git grep -nE 'BEGIN ([A-Z]+ )*PRIVATE KEY|PrivateKey *= *[A-Za-z0-9+/]{43}='
}

ui() {
    local log
    log=$(VPN_TEST=${1:-ui} timeout 80 "${@:2}" prototype/run.sh 2>&1)
    grep -oE '(PASS|FAIL|DONE) .*' <<<"$log"
    grep -q 'DONE failures=0$' <<<"$log" && return 0
    tail -n 15 <<<"$log"
    return 1
}

# Built first, so the jobs below don't wait for each other's build
(cd helper && cargo build --quiet --locked --all-targets && cargo build --quiet --release --locked) || { echo "Do not push yet."; exit 1; }

helper >"$logs/helper" 2>&1 & helper_job=$!
system >"$logs/system" 2>&1 & system_job=$!
leaks >"$logs/leaks" 2>&1 & leaks_job=$!
installer/test.sh >"$logs/installer" 2>&1 & installer_job=$!
if command -v qs >/dev/null && command -v xvfb-run >/dev/null; then
    ui >"$logs/ui" 2>&1 & ui_job=$!
    COLORS=$PWD/prototype/themes/light.json ui >"$logs/ui-light" 2>&1 & light_job=$!
    ui system helper/tests/sandbox.sh >"$logs/e2e" 2>&1 & e2e_job=$!
    ui sidebar helper/tests/sandbox.sh >"$logs/sidebar" 2>&1 & sidebar_job=$!
fi

wait "$helper_job"; report "helper: format, lint, unit, integration, security, performance" $? "$logs/helper"
wait "$system_job"; report "helper with a real NetworkManager (sandbox)" $? "$logs/system"
wait "$leaks_job"; report "no VPN configs or private keys in git" $? "$logs/leaks"
wait "$installer_job"; report "install, update, uninstall, and roll back" $? "$logs/installer"
if [ -n "${ui_job:-}" ]; then
    wait "$ui_job"; report "dialog: current theme" $? "$logs/ui"
    wait "$light_job"; report "dialog: light theme" $? "$logs/ui-light"
    wait "$e2e_job"; report "dialog to NetworkManager, end to end (sandbox)" $? "$logs/e2e"
    wait "$sidebar_job"; report "end4's own sidebar after install.sh (sandbox)" $? "$logs/sidebar"
else
    echo "FAILED  dialog: needs quickshell (qs) and xvfb-run"
    failed=1
fi

[ "$failed" -eq 0 ] && echo "All checks passed." || echo "Do not push yet."
exit "$failed"
