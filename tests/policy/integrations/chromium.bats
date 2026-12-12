#!/usr/bin/env bats
# bats file_tags=suite:policy

load ../../test_helper.bash

# === Test: Policy Inheritance Relationships ===

@test "[POLICY-ONLY] chromium-headless and chromium-full keep their intended dependency boundaries" {
  local headless_profile full_profile

  headless_profile="$(safehouse_profile --enable=chromium-headless)"
  full_profile="$(safehouse_profile --enable=chromium-full)"

  # Headless profile does NOT extend agent-browser profile
  sft_assert_includes_source "$headless_profile" "55-integrations-optional/chromium-headless.sb"
  sft_assert_omits_source "$headless_profile" "55-integrations-optional/agent-browser.sb"

  # 1. Full profile extends headless profile
  # 2. Full profile does NOT extend agent-browser profile
  sft_assert_includes_source "$full_profile" "55-integrations-optional/chromium-full.sb"
  sft_assert_includes_source "$full_profile" "55-integrations-optional/chromium-headless.sb"
  sft_assert_omits_source "$full_profile" "55-integrations-optional/agent-browser.sb"

  # Headless-only grants
  sft_assert_contains "$headless_profile" '(home-subpath "/Library/Application Support/Google/Chrome-headless")'
  sft_assert_contains "$headless_profile" '(home-subpath "/Library/Application Support/Google/Chrome for Testing-headless")'
  sft_assert_contains "$headless_profile" '(home-subpath "/Library/Application Support/Microsoft Edge-headless")'

  # Chromium: Core grants, which should be in the headless profile
  # (TODO: Draft)

  # Chrome: Core grants, which should be in the headless profile
  # (TODO: Draft)

  # Chrome for Testing: Core grants, which should be in the headless profile
  sft_assert_contains "$headless_profile" '(path-regex #"^(/private)?/var/folders/[^/]+/[^/]+/T/com\.google\.chrome\.for\.testing\.[^/]+/SingletonSocket$")'
  sft_assert_contains "$headless_profile" '(global-name-regex #"^com\.google\.chrome\.for\.testing\.crashpad\.child_port_handshake\.")'
  sft_assert_contains "$headless_profile" '(home-subpath "/Library/Application Support/Google/Chrome for Testing/Crashpad")'

  # Microsoft Edge: Core grants, which should be in the headless profile
  sft_assert_contains "$headless_profile" '(path-regex #"^(/private)?/var/folders/[^/]+/[^/]+/T/com\.microsoft\.edgemac\.[^/]+/SingletonSocket$")'
  sft_assert_contains "$headless_profile" '(home-subpath "/Library/Application Support/Microsoft Edge/Crashpad")'
}

# === Test: Launch: Headed ===

# TODO: Launch *headed* rather than headless to test --enable=chromium-full
@test "[EXECUTION] chromium-full can launch Google Chrome headless against captive.apple.com" {
  local chrome_bin
  local -a chrome_args

  chrome_bin="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  [ -x "$chrome_bin" ] || skip "Google Chrome is not installed"

  # --use-mock-keychain: Force use of the mock keychain backend so the
  #   test stays non-interactive and does not require real host keychain access.
  chrome_args=(--use-mock-keychain --no-sandbox --headless=new --dump-dom https://captive.apple.com/)

  sft_chrome_precheck "Google Chrome headless" "$chrome_bin" "${chrome_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied -- "$chrome_bin" "${chrome_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" run safehouse_ok --enable=chromium-full -- "$chrome_bin" "${chrome_args[@]}"
  sft_chrome_dump_dom_succeeded "$status" "$output"
}

@test "[EXECUTION] chromium-full can launch Microsoft Edge headed against captive.apple.com" {
  local edge_bin user_data_dir
  local -a edge_args

  edge_bin="/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
  [ -x "$edge_bin" ] || skip "Microsoft Edge is not installed"

  # --use-mock-keychain: Force use of the mock keychain backend so the
  #   test stays non-interactive and does not require real host keychain access.
  # --user-data-dir: Headed launches can't use the default profile, whose
  #   SingletonLock chromium-full (correctly) denies.
  # --remote-debugging-port=0: Lets the test observe the loaded page via CDP.
  user_data_dir="${BATS_TEST_TMPDIR}/edge-profile"
  edge_args=(--use-mock-keychain --no-sandbox --no-first-run --no-default-browser-check
    --user-data-dir="$user_data_dir" --remote-debugging-port=0
    https://captive.apple.com/)

  # Run the precheck outside Safehouse's policy but prevent Edge's updater
  # from running, as in the headless Edge test.
  sft_headed_browser_loads_captive "$user_data_dir" \
    env HOME="$SAFEHOUSE_HOST_HOME" /usr/bin/sandbox-exec -p "$(sft_edge_no_updater_policy)" "$edge_bin" "${edge_args[@]}" ||
    sft_precheck_failed "Microsoft Edge headed" "$(cat "${BATS_TEST_TMPDIR}/headed-browser.log")"

  if sft_headed_browser_loads_captive "$user_data_dir" \
      env HOME="$SAFEHOUSE_HOST_HOME" "$DIST_SAFEHOUSE" -- "$edge_bin" "${edge_args[@]}"; then
    echo "Edge loaded the page without --enable=chromium-full" >&2
    return 1
  fi

  sft_headed_browser_loads_captive "$user_data_dir" \
    env HOME="$SAFEHOUSE_HOST_HOME" "$DIST_SAFEHOUSE" --enable=chromium-full -- "$edge_bin" "${edge_args[@]}" || {
    cat "${BATS_TEST_TMPDIR}/headed-browser.log" >&2
    return 1
  }
}

# === Test: Launch: Headless ===

@test "[EXECUTION] chromium-headless can launch Google Chrome headless from inside the sandbox" {
  local chrome_bin
  local -a chrome_args

  chrome_bin="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  [ -x "$chrome_bin" ] || skip "Google Chrome is not installed"

  # --use-mock-keychain: Force use of the mock keychain backend so the
  #   test stays non-interactive and does not require real host keychain access.
  chrome_args=(--use-mock-keychain --no-sandbox --headless=new
    --dump-dom https://captive.apple.com/)

  sft_chrome_precheck "Google Chrome headless" "$chrome_bin" "${chrome_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied -- /bin/sh -c '"$0" "$@"' "$chrome_bin" "${chrome_args[@]}"

  # Launch through /bin/sh rather than directly via the .app,
  # so that Safehouse does NOT auto-grant read access to the .app bundle.
  # The necessary read grants must be spelled out in chromium-headless.sb.
  HOME="$SAFEHOUSE_HOST_HOME" run safehouse_ok --enable=chromium-headless -- /bin/sh -c '"$0" "$@"' "$chrome_bin" "${chrome_args[@]}"
  sft_chrome_dump_dom_succeeded "$status" "$output"
}

@test "[EXECUTION] chromium-headless can launch Chromium headless against captive.apple.com when installed to SAFEHOUSE_CHROMIUM_BIN" {
  local chromium_bin="${SAFEHOUSE_CHROMIUM_BIN:-}"
  local -a chromium_args

  if [[ -z "$chromium_bin" ]]; then
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      echo "SAFEHOUSE_CHROMIUM_BIN must be set in CI. Check the workflow's Chromium install step." >&2
      return 1
    fi
    skip "SAFEHOUSE_CHROMIUM_BIN is not set"
  fi
  [ -x "$chromium_bin" ] || {
    echo "SAFEHOUSE_CHROMIUM_BIN is not executable: ${chromium_bin}" >&2
    return 1
  }
  sft_warn_if_chromium_snapshot_is_old "$chromium_bin"

  # --use-mock-keychain: Force use of the mock keychain backend so the
  #   test stays non-interactive and does not require real host keychain access.
  chromium_args=(--use-mock-keychain --no-sandbox --headless=new
    --dump-dom https://captive.apple.com/)

  sft_chrome_precheck "Chromium headless" "$chromium_bin" "${chromium_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied -- "$chromium_bin" "${chromium_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" run safehouse_ok --enable=chromium-headless -- "$chromium_bin" "${chromium_args[@]}"
  sft_chrome_dump_dom_succeeded "$status" "$output"
}

@test "[EXECUTION] chromium-headless can launch Microsoft Edge headless from inside the sandbox" {
  local edge_bin
  local -a edge_args

  edge_bin="/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
  [ -x "$edge_bin" ] || skip "Microsoft Edge is not installed"

  # --use-mock-keychain: Force use of the mock keychain backend so the
  #   test stays non-interactive and does not require real host keychain access.
  edge_args=(--use-mock-keychain --no-sandbox --headless=new
    --dump-dom https://captive.apple.com/)

  # Run the Edge precheck outside Safehouse's policy but prevent Edge's updater
  # from running (as chromium-headless does) so that Edge + its subprocesses
  # terminate more quickly (by ~2 minutes).
  local precheck_output precheck_status=0
  precheck_output="$(HOME="$SAFEHOUSE_HOST_HOME" /usr/bin/sandbox-exec -p "$(sft_edge_no_updater_policy)" "$edge_bin" "${edge_args[@]}" 2>&1)" || precheck_status=$?
  sft_chrome_dump_dom_succeeded "$precheck_status" "$precheck_output" ||
    sft_precheck_failed "Microsoft Edge headless" "$precheck_output"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied -- /bin/sh -c '"$0" "$@"' "$edge_bin" "${edge_args[@]}"

  # Launch through /bin/sh rather than directly via the .app,
  # so that Safehouse does NOT auto-grant read access to the .app bundle.
  # The necessary read grants must be spelled out in chromium-headless.sb.
  HOME="$SAFEHOUSE_HOST_HOME" run safehouse_ok --enable=chromium-headless -- /bin/sh -c '"$0" "$@"' "$edge_bin" "${edge_args[@]}"
  sft_chrome_dump_dom_succeeded "$status" "$output"
}

@test "[EXECUTION] chromium-headless can launch Playwright chrome-headless-shell against captive.apple.com" {
  local headless_shell
  local -a headless_args

  headless_shell="$(sft_playwright_headless_shell)"
  [ -n "$headless_shell" ] || skip "Playwright chrome-headless-shell is not installed"

  headless_args=(--no-sandbox --headless
    --dump-dom https://captive.apple.com/)

  sft_precheck "chrome-headless-shell" env HOME="$SAFEHOUSE_HOST_HOME" "$headless_shell" "${headless_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied -- "$headless_shell" "${headless_args[@]}"

  HOME="$SAFEHOUSE_HOST_HOME" run safehouse_ok --enable=chromium-headless -- "$headless_shell" "${headless_args[@]}"
  [ "$status" -eq 0 ]
  sft_assert_contains "$output" "Success"
}

# === Test: Profile Access ===

# Asserts that chromium-full lets sandboxed code read, but not overwrite, the
# DevToolsActivePort under ~/Library/Application Support/<browser_dir>, and
# still denies reads of the rest of that browser's profile.
@test "chromium-full lets a CDP client read (but not write) Google Chrome's DevToolsActivePort, and nothing else in its profile" {
  sft_assert_cdp_port_file_readonly "Google/Chrome"
}
@test "chromium-full lets a CDP client read (but not write) Microsoft Edge's DevToolsActivePort, and nothing else in its profile" {
  sft_assert_cdp_port_file_readonly "Microsoft Edge"
}
sft_assert_cdp_port_file_readonly() {
  local browser_dir="$1"
  local fake_home profile_dir port_file cookies_file

  fake_home="$(sft_fake_home --macos-dirs)" || return 1
  profile_dir="${fake_home}/Library/Application Support/${browser_dir}"
  port_file="${profile_dir}/DevToolsActivePort"
  cookies_file="${profile_dir}/Default/Cookies"
  mkdir -p "${profile_dir}/Default"
  printf '9222\n/devtools/browser/test\n' > "$port_file"
  printf 'secret\n' > "$cookies_file"

  HOME="$fake_home" safehouse_denied -- /bin/cat "$port_file"

  HOME="$fake_home" run safehouse_ok --enable=chromium-full -- /bin/cat "$port_file"
  [ "$status" -eq 0 ]
  sft_assert_contains "$output" "/devtools/browser/test"

  HOME="$fake_home" safehouse_denied --enable=chromium-full -- /bin/sh -c 'printf "1\\n/evil\\n" > "$1"' _ "$port_file"
  sft_assert_contains "$(cat "$port_file")" "/devtools/browser/test"

  HOME="$fake_home" safehouse_denied --enable=chromium-full -- /bin/cat "$cookies_file"
}

# === Utility ===

# Fails the test (as a precheck failure) unless the browser can dump the DOM
# outside Safehouse.
sft_chrome_precheck() {
  local description="$1" browser_bin="$2"
  shift 2

  local precheck_output precheck_status=0
  precheck_output="$(HOME="$SAFEHOUSE_HOST_HOME" "$browser_bin" "$@" 2>&1)" || precheck_status=$?
  sft_chrome_dump_dom_succeeded "$precheck_status" "$precheck_output" ||
    sft_precheck_failed "$description" "$precheck_output"
}

# Succeeds when a `--dump-dom https://captive.apple.com/` launch loaded the page.
# 
# Google Chrome 155 on macOS 26+ (seen on GitHub Actions runners, 2026-10)
# dumps the DOM, then hangs on shutdown until its own watchdog kills it
# ("Teardown watchdog expired") and exits non-zero, inside or outside
# Safehouse. Tolerate that one failure; remove once Chrome fixes the hang.
sft_chrome_dump_dom_succeeded() {
  local exit_status="$1" output="$2"

  [[ "$output" == *"Success"* ]] || return 1
  [ "$exit_status" -eq 0 ] && return 0
  [[ "$output" == *"Teardown watchdog expired"* ]]
}

# Launches a headed browser with the command in "$@" (in the background), and
# succeeds once CDP shows that https://captive.apple.com/ loaded.
# Fails if the browser exits or times out first. Always kills the browser.
# The command must pass --user-data-dir=<user_data_dir> --remote-debugging-port=0
# and open https://captive.apple.com/. Output goes to headed-browser.log.
sft_headed_browser_loads_captive() {
  local user_data_dir="$1"
  shift

  local port_file="${user_data_dir}/DevToolsActivePort"
  local launcher_pid port loaded=1 _

  rm -f "$port_file"
  "$@" >"${BATS_TEST_TMPDIR}/headed-browser.log" 2>&1 &
  launcher_pid=$!

  for _ in $(seq 1 60); do
    kill -0 "$launcher_pid" 2>/dev/null || break
    if [ -s "$port_file" ]; then
      port="$(head -n 1 "$port_file")"
      if curl -fsS "http://127.0.0.1:${port}/json/list" 2>/dev/null | grep -q '"title": "Success"'; then
        loaded=0
        break
      fi
    fi
    sleep 0.5
  done

  # The launcher (Safehouse or sandbox-exec) may not be the browser process,
  # so kill by the profile dir, which every browser process has in its argv.
  pkill -f -- "--user-data-dir=${user_data_dir}" 2>/dev/null || true
  wait "$launcher_pid" 2>/dev/null || true
  return "$loaded"
}

# A sandbox-exec policy that allows everything except Edge's updater.
# Edge + its subprocesses then terminate more quickly (by ~2 minutes).
sft_edge_no_updater_policy() {
  echo '(version 1) (allow default) (deny process-exec (regex #"/EdgeUpdater\.app/Contents/MacOS/EdgeUpdater$"))'
}

# In CI, emits a GitHub Actions warning annotation when the pinned Chromium
# snapshot is old, as a reminder to bump the pin in tests-macos.yml.
sft_warn_if_chromium_snapshot_is_old() {
  local chromium_bin="$1"
  local max_age_days=182  # ~6 months
  local built_epoch age_days

  [[ "${GITHUB_ACTIONS:-}" == "true" ]] || return 0

  # Approximate the build-time from the binary in the snapshot zip
  built_epoch="$(stat -f %m "$chromium_bin")" || return 0
  age_days=$(( ($(date +%s) - built_epoch) / 86400 ))
  if (( age_days > max_age_days )); then
    echo "::warning title=Chromium snapshot is old::The pinned Chromium snapshot used by chromium.bats was built ${age_days} days ago. Bump the pin in .github/workflows/tests-macos.yml." >&3
  fi
}

# Locates the newest chrome-headless-shell, returning its path.
# Returns "" if not found.
sft_playwright_headless_shell() {
  local cache_root candidate newest=""

  cache_root="${SAFEHOUSE_HOST_HOME}/Library/Caches/ms-playwright"

  shopt -s nullglob
  for candidate in "$cache_root"/chromium_headless_shell-*/chrome-headless-shell-mac-*/chrome-headless-shell; do
    newest="$candidate"
  done
  shopt -u nullglob

  printf '%s\n' "$newest"
}
