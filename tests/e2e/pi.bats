#!/usr/bin/env bats
# bats file_tags=suite:e2e

load ../test_helper.bash
load tmux_utils.bash
load agent_tui_harness.bash

@test "[E2E-TUI] pi boots and completes roundtrip" {
  sft_require_cmd_or_skip "pi"
  # Skip if fd or rg missing because pi downloads its own copy at launch
  # when they are missing and rejects prompts until that finishes,
  # which outlasts this test's timeouts
  sft_require_cmd_or_skip "fd"
  sft_require_cmd_or_skip "rg"
  sft_require_env_or_skip "ANTHROPIC_API_KEY"

  local agent_home="${AGENT_TUI_WORKDIR}/pi-home"

  mkdir -p "${agent_home}"

  ANTHROPIC_API_KEY="${ANTHROPIC_API_KEY}" \
  PI_CODING_AGENT_DIR="${agent_home}" \
  sft_tmux_start \
    safehouse --env-pass=ANTHROPIC_API_KEY,PI_CODING_AGENT_DIR -- \
    "PI_SKIP_VERSION_CHECK=1" \
    pi --model anthropic/claude-sonnet-5:low
  sft_tmux_wait_until_regex "claude-sonnet"
  sft_tmux_assert_roundtrip
}