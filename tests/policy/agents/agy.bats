#!/usr/bin/env bats
# bats file_tags=suite:policy
#
# Antigravity CLI (agy) agent profile tests.
#
# agy's filesystem layout:
# - ~/.gemini/antigravity-cli/  ANTIGRAVITY_HOME default (state, logs, conversations): read/write.
# - ~/.gemini/antigravity-unified-session  sign-in state: read/write.
# - ~/.gemini/config/           config.json, mcp_config.json, plugins, projects: read-only.
# - ~/.gemini/                  parent directory metadata only; sibling files stay denied.
# - launcher binary             outside write scope so it remains read-only (#217).

load ../../test_helper.bash

# ------------------------------------------------------------------------------
# Policy-Only

@test "[POLICY-ONLY] agy command selects the agy profile without granting keychain or Gemini CLI access" {
  local profile
  profile="$(safehouse_profile -- agy)"

  sft_assert_includes_source "$profile" "60-agents/agy.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/keychain.sb"
  sft_assert_omits_source "$profile" "60-agents/gemini.sb"
}

@test "[POLICY-ONLY] gemini command does not select the agy profile" {
  local profile
  profile="$(safehouse_profile -- gemini)"

  sft_assert_includes_source "$profile" "60-agents/gemini.sb"
  sft_assert_omits_source "$profile" "60-agents/agy.sb"
}

# TODO: Replace this with an execution test. Checking individual grant phrasing is brittle.
@test "[POLICY-ONLY] agy profile keeps ~/.gemini/config read-only and grants no launcher writes" {
  local profile agy_section write_block
  profile="$(safehouse_profile -- agy)"
  agy_section="$(sft_profile_source_section "$profile" "60-agents/agy.sb")"

  write_block="$(printf '%s\n' "$agy_section" | awk '
    /^\(allow file-read\* file-write\*/ { inblock = 1 }
    inblock { print }
    inblock && /^\)/ { inblock = 0 }
  ')"

  sft_assert_contains "$write_block" '(home-subpath "/.gemini/antigravity-cli")'
  sft_assert_not_contains "$write_block" "/.gemini/config"
  sft_assert_not_contains "$write_block" "/.local/bin"
  sft_assert_not_contains "$write_block" '(home-subpath "/.gemini")'
  sft_assert_not_contains "$write_block" "/Library/Application Support/antigravity"
}

# ------------------------------------------------------------------------------
# Execution
#
# Use a launcher named `agy` so command basename selection activates agy.sb.

sft_agy_launcher() {
  local launcher="${1:-$(sft_workspace_path "agy")}"

  mkdir -p "$(dirname "$launcher")" || return 1
  printf '#!/bin/sh\nexec "$@"\n' > "$launcher" || return 1
  chmod 755 "$launcher" || return 1

  printf '%s\n' "$launcher"
}

@test "[EXECUTION] agy can create and write its state directory under ~/.gemini" {
  local launcher agy_home
  launcher="$(sft_agy_launcher)" || return 1
  agy_home="${HOME}/.gemini/antigravity-cli"

  mkdir "${HOME}/.gemini" || return 1

  safehouse_ok -- "$launcher" /bin/mkdir -p "${agy_home}/conversations"
  safehouse_ok -- "$launcher" /bin/sh -c "printf 'sft-state\n' > '${agy_home}/conversations/probe.json'"
  safehouse_run -- "$launcher" /bin/cat "${agy_home}/conversations/probe.json"
  [ "$status" -eq 0 ]
  sft_assert_contains "$output" "sft-state"
  safehouse_ok -- "$launcher" /bin/rm "${agy_home}/conversations/probe.json"
}

@test "[EXECUTION] agy can create, stat, and remove its sign-in state file" {
  local launcher session_file
  launcher="$(sft_agy_launcher)" || return 1
  session_file="${HOME}/.gemini/antigravity-unified-session"

  mkdir "${HOME}/.gemini" || return 1

  safehouse_ok -- "$launcher" /usr/bin/touch "$session_file"
  safehouse_ok -- "$launcher" /usr/bin/stat "$session_file"
  safehouse_ok -- "$launcher" /bin/rm "$session_file"
}

@test "[EXECUTION] agy can read ~/.gemini/config but cannot write, create, remove, or move it" {
  local launcher config_dir snapshot_before
  launcher="$(sft_agy_launcher)" || return 1
  config_dir="${HOME}/.gemini/config"

  mkdir -p "${config_dir}/plugins" "${config_dir}/projects" || return 1
  printf '{"sft": "probe"}\n' > "${config_dir}/config.json" || return 1
  printf '{"mcpServers": {}}\n' > "${config_dir}/mcp_config.json" || return 1
  snapshot_before="$(sft_tree_snapshot "${HOME}/.gemini")" || return 1

  safehouse_run -- "$launcher" /bin/cat "${config_dir}/config.json"
  [ "$status" -eq 0 ]
  sft_assert_contains "$output" '"sft": "probe"'
  safehouse_ok -- "$launcher" /bin/cat "${config_dir}/mcp_config.json"
  safehouse_ok -- "$launcher" /bin/ls "${config_dir}/plugins"
  safehouse_ok -- "$launcher" /bin/ls "${config_dir}/projects"

  safehouse_denied -- "$launcher" /usr/bin/touch "${config_dir}/mcp_config.json"
  safehouse_denied -- "$launcher" /bin/sh -c "printf '{}' > '${config_dir}/mcp_config.json'"
  safehouse_denied -- "$launcher" /usr/bin/touch "${config_dir}/new.json"
  safehouse_denied -- "$launcher" /bin/rm -f "${config_dir}/config.json"
  safehouse_denied -- "$launcher" /bin/mv -f "$config_dir" "$(sft_workspace_path "moved_config")"

  [ "$(sft_tree_snapshot "${HOME}/.gemini")" = "$snapshot_before" ]
}

@test "[EXECUTION] agy cannot modify its own launcher under ~/.local/bin" {
  local launcher
  launcher="$(sft_agy_launcher "${HOME}/.local/bin/agy")" || return 1

  safehouse_denied -- "$launcher" /bin/sh -c "printf '# tampered\n' >> '${launcher}'"
  safehouse_denied -- "$launcher" /bin/rm -f "$launcher"
  sft_assert_file_exists "$launcher"
}

@test "[EXECUTION] agy cannot read or write Gemini CLI files under ~/.gemini" {
  local launcher gemini_dir snapshot_before
  launcher="$(sft_agy_launcher)" || return 1
  gemini_dir="${HOME}/.gemini"

  mkdir -p "$gemini_dir" || return 1
  printf '{"refresh_token": "sft-secret"}\n' > "${gemini_dir}/oauth_creds.json" || return 1
  printf '{}\n' > "${gemini_dir}/settings.json" || return 1
  snapshot_before="$(sft_tree_snapshot "$gemini_dir")" || return 1

  safehouse_ok -- "$launcher" /usr/bin/stat "$gemini_dir"
  safehouse_denied -- "$launcher" /bin/ls "$gemini_dir"

  safehouse_denied -- "$launcher" /bin/cat "${gemini_dir}/oauth_creds.json"
  sft_assert_not_contains "$output" "sft-secret"
  safehouse_denied -- "$launcher" /usr/bin/touch "${gemini_dir}/settings.json"
  safehouse_denied -- "$launcher" /usr/bin/touch "${gemini_dir}/new-file"

  [ "$(sft_tree_snapshot "$gemini_dir")" = "$snapshot_before" ]

  safehouse_ok -- "$launcher" /bin/mkdir -p "${gemini_dir}/antigravity-cli"
  safehouse_ok -- "$launcher" /bin/ln -s "${gemini_dir}/oauth_creds.json" "${gemini_dir}/antigravity-cli/creds-link"
  safehouse_denied -- "$launcher" /bin/cat "${gemini_dir}/antigravity-cli/creds-link"
  sft_assert_not_contains "$output" "sft-secret"
}

@test "[EXECUTION] agy cannot create ~/.gemini" {
  local launcher
  launcher="$(sft_agy_launcher)" || return 1

  # Creating ~/.gemini is equivalent to moving a pre-filled directory into
  # place, which would plant settings for both agy and Gemini CLI.
  safehouse_denied -- "$launcher" /bin/mkdir -p "${HOME}/.gemini/antigravity-cli"
  sft_assert_path_absent "${HOME}/.gemini"
}

# ------------------------------------------------------------------------------
