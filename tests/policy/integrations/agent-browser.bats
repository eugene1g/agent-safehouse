#!/usr/bin/env bats
# bats file_tags=suite:policy

load ../../test_helper.bash

# Overrides the shared teardown (test_helper.bash) to also stop any agent-browser daemon a test
# started and remove its session files, which in-test cleanup misses when an assertion fails.
teardown() {
  local session

  for session in "${agent_browser_sessions[@]:-}"; do
    [ -n "$session" ] || continue
    HOME="$SAFEHOUSE_HOST_HOME" PATH="$SAFEHOUSE_HOST_PATH" \
      "$agent_browser_bin" --session "$session" close >/dev/null 2>&1 || true
    rm -f -- "$SAFEHOUSE_HOST_HOME/.agent-browser/$session".*
  done

  sft_teardown_test_env
}

# === Tests ===

@test "[POLICY-ONLY] enable=agent-browser adds state access and only its intended dependencies" {
  local profile
  profile="$(safehouse_profile --enable=agent-browser)"

  sft_assert_includes_source "$profile" "55-integrations-optional/agent-browser.sb"
  sft_assert_includes_source "$profile" "55-integrations-optional/chromium-full.sb"
  sft_assert_includes_source "$profile" "55-integrations-optional/chromium-headless.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/electron.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/macos-gui.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/shell-init.sb"
}

@test "[EXECUTION] enable=agent-browser lets the agent-browser CLI start its daemon and drive a page" {
  local smoke_url expected_title precheck_session sandboxed_session output

  sft_command_path_or_skip agent_browser_bin agent-browser
  [ -n "$(sft_agent_browser_chrome_bin)" ] || skip "agent-browser Chrome for Testing runtime is not installed"

  smoke_url='data:text/html,<title>Safehouse%20agent-browser%20CLI%20smoke</title><h1>ok</h1>'
  expected_title='Safehouse agent-browser CLI smoke'

  # Define separate sessions, so sandboxed CLI cannot reuse daemon the precheck started
  precheck_session="sft-precheck-$$-${BATS_TEST_NUMBER}"
  sandboxed_session="sft-sandboxed-$$-${BATS_TEST_NUMBER}"
  agent_browser_sessions=("$precheck_session" "$sandboxed_session")

  # Precheck: Ensure agent-browser works unsandboxed
  if ! output="$(HOME="$SAFEHOUSE_HOST_HOME" PATH="$SAFEHOUSE_HOST_PATH" \
    sft_agent_browser_roundtrip "$precheck_session" 2>&1)" ||
    [[ "$output" != *"$expected_title"* ]]; then
    sft_precheck_failed "agent-browser" "$output"
  fi

  # Ensure agent-browser works sandboxed
  if ! output="$(HOME="$SAFEHOUSE_HOST_HOME" \
    sft_agent_browser_roundtrip "$sandboxed_session" safehouse_ok --enable=agent-browser -- 2>&1)"; then
    printf '%s\n' "$output" >&2
    return 1
  fi
  sft_assert_contains "$output" "$expected_title"
}

# TODO: Consider deleting this test, since it is superseded by the test
#       "[EXECUTION] enable=agent-browser lets the agent-browser CLI start its daemon and drive a page"
@test "[EXECUTION] enable=agent-browser lets the downloaded Chrome for Testing runtime launch when invoked indirectly" {
  local chrome_bin smoke_url expected_title
  local -a chrome_args
  local precheck_output_file allowed_output_file precheck_output allowed_output
  local precheck_status allowed_status

  chrome_bin="$(sft_agent_browser_chrome_bin)"
  [ -n "$chrome_bin" ] || skip "agent-browser Chrome for Testing runtime is not installed"

  smoke_url='data:text/html,<title>Safehouse%20agent-browser%20smoke</title><h1>ok</h1>'
  expected_title='Safehouse agent-browser smoke'
  chrome_args=(--use-mock-keychain --no-sandbox --headless=new --dump-dom "$smoke_url")

  precheck_output_file="$(mktemp "/tmp/sft-agent-browser-precheck.XXXXXX")" || return 1
  precheck_status=0
  HOME="$SAFEHOUSE_HOST_HOME" "$chrome_bin" "${chrome_args[@]}" >"$precheck_output_file" 2>&1 || precheck_status=$?
  precheck_output="$(<"$precheck_output_file")"
  rm -f -- "$precheck_output_file"

  if [[ "$precheck_status" -ne 0 && "$precheck_output" != *"$expected_title"* ]]; then
    sft_precheck_failed "agent-browser Chrome for Testing" "$precheck_output"
  fi
  sft_assert_contains "$precheck_output" "$expected_title"

  # Validate the underlying runtime bundle instead of the agent-browser CLI.
  # Recent upstream native releases still report open IPC reliability bugs under
  # Safehouse-relevant flows: https://github.com/vercel-labs/agent-browser/issues/322
  #
  # Keep the negative half to plain file reads. Launching the denied browser
  # bundle locally makes macOS surface a Crash Reporter dialog for the aborted
  # Chrome-for-Testing process.
  HOME="$SAFEHOUSE_HOST_HOME" safehouse_denied \
    --enable=chromium-full \
    -- /bin/sh -c '/usr/bin/head -c 4 "$1" >/dev/null' \
    _ "$chrome_bin"

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_ok \
    --enable=agent-browser \
    -- /bin/sh -c '/usr/bin/head -c 4 "$1" >/dev/null' \
    _ "$chrome_bin"

  allowed_output_file="$(mktemp "/tmp/sft-agent-browser-allowed.XXXXXX")" || return 1
  allowed_status=0
  HOME="$SAFEHOUSE_HOST_HOME" safehouse_ok \
    --enable=agent-browser \
    -- /bin/sh -c '"$1" --use-mock-keychain --no-sandbox --headless=new --dump-dom "$2"' \
    _ "$chrome_bin" "$smoke_url" >"$allowed_output_file" 2>&1 || allowed_status=$?
  allowed_output="$(<"$allowed_output_file")"
  rm -f -- "$allowed_output_file"

  [ "$allowed_status" -eq 0 ] || sft_assert_contains "$allowed_output" "$expected_title"
  sft_assert_contains "$allowed_output" "$expected_title"
}

# === Utility ===

sft_agent_browser_chrome_bin() {
  local candidate newest=""

  shopt -s nullglob
  for candidate in "$SAFEHOUSE_HOST_HOME"/.agent-browser/browsers/chrome-*/Google\ Chrome\ for\ Testing.app/Contents/MacOS/Google\ Chrome\ for\ Testing; do
    newest="$candidate"
  done
  shopt -u nullglob

  printf '%s\n' "$newest"
}

# Opens $smoke_url in an agent-browser session, prints the page title, then closes the session.
# Any arguments after the session name are a command prefix to run each CLI call under,
# such as a Safehouse invocation.
sft_agent_browser_roundtrip() {
  local session="$1"
  shift

  # Start the session's daemon, which binds its socket and launches Chrome.
  # NOTE: --no-sandbox is required when running Chrome inside Safehouse's own sandbox.
  # NOTE: Ignore exit status of `open` because it can timeout after 30s waiting
  #       for Chrome to launch, which often happens on a cold launch.
  "$@" "$agent_browser_bin" --session "$session" open "$smoke_url" --args --no-sandbox || true
  # Wait for Chrome to launch. Prove the daemon serves commands over its socket.
  "$@" "$agent_browser_bin" --session "$session" get title || return 1
  # Cleanup
  "$@" "$agent_browser_bin" --session "$session" close
}
