#!/usr/bin/env bats
# bats file_tags=suite:policy
#
# Lint: Grants under a macOS-native app dir must match those on its XDG-default
# twins, so that a rule narrowing one cannot be bypassed by setting XDG_* (#220).
# See xdg_twins.awk for what is compared, and xdg-twins-allowlist.txt for the
# known violations.
#
load ../../test_helper.bash

# Prints the violations found in the given profiles, one per line, sorted.
xdg_twins_check() {
  local violations
  violations="$(awk -f "${BATS_TEST_DIRNAME}/xdg_twins.awk" "$@")" || return 1
  [ -z "$violations" ] || printf '%s\n' "$violations" | LC_ALL=C sort
}

# Prints the violations found in Safehouse's profiles, in assembly order.
xdg_twins_check_repo_profiles() {
  local profile
  local -a profiles=()

  while IFS= read -r profile; do
    profiles+=("$profile")
  done < <(find "${SAFEHOUSE_REPO_ROOT}/profiles" -type f -name '*.sb' | LC_ALL=C sort)
  [ "${#profiles[@]}" -gt 0 ] || return 1

  xdg_twins_check "${profiles[@]}"
}

# Prints the entries of the allowlist file, without comments or blank lines.
xdg_twins_allowlist_entries() {
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "${BATS_TEST_DIRNAME}/xdg-twins-allowlist.txt"
}

# Returns 0 if the violation is for the entry's path or a path under it.
xdg_twins_entry_matches() {
  local entry="$1"
  local violation="$2"

  case "$violation" in
    "${entry}: "* | "${entry}/"*) return 0 ;;
  esac
  return 1
}

# Writes a profile fixture under the test's temp dir and prints its path.
xdg_twins_fixture() {
  local path
  path="$(mktemp "${BATS_TEST_TMPDIR}/fixture.XXXXXX")"
  cat >"$path"
  printf '%s\n' "$path"
}

@test "[POLICY-ONLY] grants under macOS-native app dirs match their XDG twins, except allowlisted ones" {
  local violations entries violation entry matched
  local new_violations="" stale_entries=""

  violations="$(xdg_twins_check_repo_profiles)"
  entries="$(xdg_twins_allowlist_entries)"

  while IFS= read -r violation; do
    [ -n "$violation" ] || continue
    matched=0
    while IFS= read -r entry; do
      if xdg_twins_entry_matches "$entry" "$violation"; then
        matched=1
        break
      fi
    done <<<"$entries"
    [ "$matched" -eq 1 ] || new_violations+="  ${violation}"$'\n'
  done <<<"$violations"

  while IFS= read -r entry; do
    matched=0
    while IFS= read -r violation; do
      if xdg_twins_entry_matches "$entry" "$violation"; then
        matched=1
        break
      fi
    done <<<"$violations"
    [ "$matched" -eq 1 ] || stale_entries+="  ${entry}"$'\n'
  done <<<"$entries"

  if [ -n "$new_violations" ]; then
    printf 'Grants under a macOS-native app dir that do not match its XDG twins.\n' >&2
    printf 'Give the XDG twins the same rules as the macOS-native path:\n%s' "$new_violations" >&2
  fi
  if [ -n "$stale_entries" ]; then
    printf 'Entries in xdg-twins-allowlist.txt that match no violation. Remove them:\n%s' "$stale_entries" >&2
  fi
  [ -z "$new_violations" ] && [ -z "$stale_entries" ]
}

@test "[POLICY-ONLY] XDG twin lint reports an XDG twin that is broader than its macOS path" {
  local profile
  # Same shape as Poetry's rules before #220 was fixed.
  profile="$(xdg_twins_fixture <<'SB'
(allow file-read* file-write*
    (home-subpath "/.config/tool")
)
(allow file-read*
    (home-literal "/Library/Application Support/tool/config.toml")
)
SB
)"

  run xdg_twins_check "$profile"
  [ "$status" -eq 0 ]
  [ "$output" = "~/Library/Application Support/tool/*: macOS --, ~/.config/tool/* rw (XDG twin is broader)
~/Library/Application Support/tool/config.toml: macOS r-, ~/.config/tool/config.toml rw (XDG twin is broader)
~/Library/Application Support/tool: macOS --, ~/.config/tool rw (XDG twin is broader)" ]
}

@test "[POLICY-ONLY] XDG twin lint reports a macOS path whose XDG twins are missing" {
  local profile
  profile="$(xdg_twins_fixture <<'SB'
(allow file-read* file-write*
    (home-subpath "/Library/Application Support/tool")
)
SB
)"

  run xdg_twins_check "$profile"
  [ "$status" -eq 0 ]
  [ "$output" = "~/Library/Application Support/tool/*: macOS rw, XDG twins -- (XDG twin is missing)
~/Library/Application Support/tool: macOS rw, XDG twins -- (XDG twin is missing)" ]
}

@test "[POLICY-ONLY] XDG twin lint accepts XDG twins with the same rules" {
  local profile
  # A later deny wins over an earlier allow, in both layouts.
  profile="$(xdg_twins_fixture <<'SB'
(allow file-read* file-write*
    (home-subpath "/Library/Application Support/tool")
    (home-subpath "/.config/tool")
    (home-subpath "/.local/share/tool")
)
(deny file-write*
    (home-literal "/Library/Application Support/tool/config.toml")
    (home-subpath "/Library/Application Support/tool/python")
    (home-literal "/.config/tool/config.toml")
    (home-subpath "/.config/tool/python")
    (home-literal "/.local/share/tool/config.toml")
    (home-subpath "/.local/share/tool/python")
)
SB
)"

  run xdg_twins_check "$profile"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "[POLICY-ONLY] XDG twin lint accepts rules split between the XDG config and data twins" {
  local profile
  # Same shape as Poetry's rules after #220 was fixed.
  profile="$(xdg_twins_fixture <<'SB'
(allow file-read*
    (home-subpath "/Library/Application Support/tool/python")
    (home-literal "/Library/Application Support/tool/config.toml")
    (home-subpath "/.local/share/tool/python")
    (home-literal "/.config/tool/config.toml")
)
SB
)"

  run xdg_twins_check "$profile"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "[POLICY-ONLY] XDG twin lint rejects a home-* filter nested in another filter of a file rule" {
  local profile
  profile="$(xdg_twins_fixture <<'SB'
(allow file-read*
    (require-all (home-subpath "/.config/tool") (vnode-type REGULAR-FILE))
)
SB
)"

  run xdg_twins_check "$profile"
  [ "$status" -ne 0 ]
  [[ "$output" == *"(home-subpath ...) nested inside (require-all ...) is not supported"* ]]
}
