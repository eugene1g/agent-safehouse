#!/usr/bin/env bats
# bats file_tags=suite:e2e

load ../test_helper.bash
load tmux_utils.bash
load agent_tui_harness.bash

@test "[E2E-TUI] agy boots and completes roundtrip" {
  sft_require_cmd_or_skip "agy"
  sft_require_env_or_skip "GEMINI_API_KEY"

  local agent_home="${AGENT_TUI_WORKDIR}/agy-home"
  local config_dir="${agent_home}/.gemini/antigravity-cli"
  local auth_log_path="${AGENT_TUI_ROOT}/agy-login.log"
  local tui_log_path="${AGENT_TUI_WORKDIR}/agy.log"

  # Wait for the input bar hint rather than the splash banner.
  AGENT_TUI_READY_PATTERN='\? for shortcuts'

  prepare_agent_state "${agent_home}" "${config_dir}"
  login_agent "${config_dir}" "${auth_log_path}"
  configure_agent_tui

  GEMINI_API_KEY="${GEMINI_API_KEY}" \
  HOME="${agent_home}" \
    sft_tmux_start \
      safehouse --env-pass=GEMINI_API_KEY -- \
      "AGY_CLI_DISABLE_AUTO_UPDATE=true" \
      agy --log-file "${tui_log_path}"
  sft_agent_tui_handle_startup_gates
  sft_tmux_assert_roundtrip
}

prepare_agent_state() {
  local _agent_home="$1"
  local config_dir="$2"

  mkdir -p "${config_dir}/cache"

  # With modelProvider set, agy skips the Google sign-in and reads the key from
  # GEMINI_API_KEY. The key alone has no effect.
  cat >"${config_dir}/settings.json" <<EOF
{
  "modelProvider": "gemini",
  "trustedWorkspaces": ["${AGENT_TUI_WORKDIR}"]
}
EOF

  # Skip the first-run screens. One is a data collection opt-in that is checked
  # by default and that Enter toggles rather than submits.
  cat >"${config_dir}/cache/onboarding.json" <<'EOF'
{
  "consumerOnboardingComplete": true,
  "enterpriseOnboardingComplete": true,
  "onboardingComplete": true
}
EOF
}

login_agent() {
  local _config_dir="$1"
  local _auth_log_path="$2"

  return 0
}

configure_agent_tui() {
  # Startup takes up to ~18s in CI. Right after a VM boots it can take over 60s,
  # because macOS is still busy reading the disk. Let the VM settle first.
  if (( AGENT_TUI_STARTUP_WAIT_SECS < 60 )); then
    AGENT_TUI_STARTUP_WAIT_SECS=60
  fi
}
