#!/usr/bin/env bats
# bats file_tags=suite:e2e

load ../test_helper.bash
load tmux_utils.bash
load agent_tui_harness.bash

@test "[E2E-TUI] agy boots and completes roundtrip" {
  sft_require_cmd_or_skip "agy"

  local agent_home="${HOME}"
  local config_dir="${agent_home}/.gemini/config"
  local auth_log_path="${AGENT_TUI_ROOT}/agy-login.log"
  local tui_log_path="${AGENT_TUI_WORKDIR}/agy.log"

  # Wait for the signed-in input bar hint rather than the splash banner or
  # trust prompt.
  AGENT_TUI_READY_PATTERN='\? for shortcuts'
  sft_agent_tui_add_gate 'Do you trust the contents of this project\?' Enter
  sft_agent_tui_add_skip_gate 'You are currently not signed in|Select login method:' \
    'agy is not signed in'

  prepare_agent_state "${agent_home}" "${config_dir}"
  login_agent "${config_dir}" "${auth_log_path}"
  configure_agent_tui

  # Use --no-server so the embedded language server runs inside Safehouse
  # instead of attaching to an unsandboxed shared server daemon.
  sft_tmux_start \
    safehouse -- \
    agy --no-server --log-file "${tui_log_path}"
  sft_agent_tui_handle_startup_gates
  sft_tmux_assert_roundtrip
}

prepare_agent_state() {
  local _agent_home="$1"
  local _config_dir="$2"

  # agy authenticates via the macOS Keychain and reads optional settings from
  # ~/.gemini/config while writing state under ~/.gemini/antigravity-cli, so
  # keep the host HOME restored by the harness.
  return 0
}

login_agent() {
  local _config_dir="$1"
  local auth_log_path="$2"

  sft_safehouse_run_capture "${auth_log_path}" agy login --status \
    || skip "agy is not signed in (agy login --status failed)"
}

configure_agent_tui() {
  if (( AGENT_TUI_STARTUP_WAIT_SECS < 30 )); then
    AGENT_TUI_STARTUP_WAIT_SECS=30
  fi
  if (( AGENT_TUI_RESPONSE_TIMEOUT_SECS < 60 )); then
    AGENT_TUI_RESPONSE_TIMEOUT_SECS=60
  fi
  AGENT_TUI_PROMPT_VISIBLE_MODE="none"
  AGENT_TUI_PRE_PROMPT_DELAY_SECS=1
  AGENT_TUI_PROMPT_SEND_MODE="slow"
  AGENT_TUI_PROMPT_CHAR_DELAY_SECS=0.05
  AGENT_TUI_SUBMIT_DELAY_SECS=1
}
