#!/usr/bin/env bats
# bats file_tags=suite:policy
#
# Antigravity CLI (agy) agent profile tests.
#
# agy's layout:
# - ~/.gemini/antigravity-cli/  ANTIGRAVITY_HOME default: state, logs, conversations.
#                               Read/write in sandbox.
# - ~/.gemini/config/           Settings: config.json, mcp_config.json.
#                               Read-only in sandbox.
# - macOS keychain              Sign-in token. Keychain integration is injected.
#
# Everything else under ~/.gemini belongs to Gemini CLI and stays inaccessible.
#
load ../../test_helper.bash

# ------------------------------------------------------------------------------
# Policy-Only

@test "[POLICY-ONLY] agy command selects the agy profile and auto-injects keychain profile" {
  local profile
  profile="$(safehouse_profile -- agy)"

  sft_assert_includes_source "$profile" "60-agents/agy.sb"
  sft_assert_includes_source "$profile" "55-integrations-optional/keychain.sb"
  sft_assert_omits_source "$profile" "60-agents/gemini.sb"
}

@test "[POLICY-ONLY] gemini command does not select the agy profile" {
  local profile
  profile="$(safehouse_profile -- gemini)"

  sft_assert_includes_source "$profile" "60-agents/gemini.sb"
  sft_assert_omits_source "$profile" "60-agents/agy.sb"
}

# ------------------------------------------------------------------------------
# Execution
#
# A launcher named `agy` in the workspace is used so the agent profile is
# actually selected (command basename match).

sft_agy_launcher() {
  local launcher
  launcher="$(sft_workspace_path "agy")" || return 1

  printf '#!/bin/sh\nexec "$@"\n' > "$launcher" || return 1
  chmod 755 "$launcher" || return 1

  printf '%s\n' "$launcher"
}

@test "[EXECUTION] agy can create and write its state directory under ~/.gemini" {
  local launcher agy_home
  launcher="$(sft_agy_launcher)" || return 1
  agy_home="${HOME}/.gemini/antigravity-cli"

  # Outside sandbox, create ~/.gemini, as signing in to agy does
  mkdir "${HOME}/.gemini" || return 1

  # Ensure can create ANTIGRAVITY_HOME, then write and read state in it
  safehouse_ok -- "$launcher" /bin/mkdir -p "${agy_home}/conversations"
  safehouse_ok -- "$launcher" /bin/sh -c "printf 'sft-state\n' > '${agy_home}/conversations/probe.json'"
  safehouse_run -- "$launcher" /bin/cat "${agy_home}/conversations/probe.json"
  [ "$status" -eq 0 ]
  [ "$output" = "sft-state" ]
  safehouse_ok -- "$launcher" /bin/rm "${agy_home}/conversations/probe.json"
}

@test "[EXECUTION] agy can read its settings but not write them" {
  # NOTE: mcp_config.json defines MCP servers, which the user's agy
  #       later starts outside the sandbox.

  local launcher config_dir snapshot_before
  launcher="$(sft_agy_launcher)" || return 1
  config_dir="${HOME}/.gemini/config"

  # Outside sandbox, write settings
  mkdir -p "$config_dir" || return 1
  printf '{"sft": "probe"}\n' > "${config_dir}/config.json" || return 1
  printf '{"mcpServers": {}}\n' > "${config_dir}/mcp_config.json" || return 1
  snapshot_before="$(sft_tree_snapshot "${HOME}/.gemini")" || return 1

  # Ensure can read settings
  safehouse_run -- "$launcher" /bin/cat "${config_dir}/config.json"
  [ "$status" -eq 0 ]
  sft_assert_contains "$output" '"sft": "probe"'
  safehouse_ok -- "$launcher" /bin/cat "${config_dir}/mcp_config.json"

  # Ensure cannot write, create, remove or move settings
  safehouse_denied -- "$launcher" /usr/bin/touch "${config_dir}/mcp_config.json"
  safehouse_denied -- "$launcher" /bin/sh -c "printf '{}' > '${config_dir}/mcp_config.json'"
  safehouse_denied -- "$launcher" /usr/bin/touch "${config_dir}/new.json"
  safehouse_denied -- "$launcher" /bin/rm "${config_dir}/config.json"
  safehouse_denied -- "$launcher" /bin/mv "$config_dir" "$(sft_workspace_path "moved_config")"

  # Ensure nothing changed
  [ "$(sft_tree_snapshot "${HOME}/.gemini")" = "$snapshot_before" ]
}

@test "[EXECUTION] agy cannot read or write Gemini CLI's files under ~/.gemini" {
  local launcher gemini_dir snapshot_before
  launcher="$(sft_agy_launcher)" || return 1
  gemini_dir="${HOME}/.gemini"

  # Outside sandbox, write Gemini CLI's credentials and settings
  mkdir -p "$gemini_dir" || return 1
  printf '{"refresh_token": "sft-secret"}\n' > "${gemini_dir}/oauth_creds.json" || return 1
  printf '{}\n' > "${gemini_dir}/settings.json" || return 1
  snapshot_before="$(sft_tree_snapshot "$gemini_dir")" || return 1

  # Ensure can stat ~/.gemini itself, but cannot list it
  safehouse_ok -- "$launcher" /usr/bin/stat "$gemini_dir"
  safehouse_denied -- "$launcher" /bin/ls "$gemini_dir"

  # Ensure cannot read or write Gemini CLI's files
  safehouse_denied -- "$launcher" /bin/cat "${gemini_dir}/oauth_creds.json"
  sft_assert_not_contains "$output" "sft-secret"
  safehouse_denied -- "$launcher" /usr/bin/touch "${gemini_dir}/settings.json"
  safehouse_denied -- "$launcher" /usr/bin/touch "${gemini_dir}/new-file"

  # Ensure nothing changed
  [ "$(sft_tree_snapshot "$gemini_dir")" = "$snapshot_before" ]
}

@test "[EXECUTION] agy cannot create ~/.gemini" {
  local launcher
  launcher="$(sft_agy_launcher)" || return 1

  # NOTE: Creating ~/.gemini is indistinguishable from moving a pre-filled
  #       one into place, which would plant settings for Gemini CLI and agy.
  safehouse_denied -- "$launcher" /bin/mkdir -p "${HOME}/.gemini/antigravity-cli"
  sft_assert_path_absent "${HOME}/.gemini"
}
