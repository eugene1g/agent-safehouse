#!/usr/bin/env bats
# bats file_tags=suite:policy

load ../../test_helper.bash

@test "[POLICY-ONLY] default policy denies writes to <workdir>/.git/hooks after all grants" {
  local workspace_real profile append_profile

  workspace_real="$(realpath "$SAFEHOUSE_WORKSPACE")"
  append_profile="$(sft_workspace_path "extra.sb")"
  printf ';; custom-marker\n' > "$append_profile"

  profile="$(safehouse_profile --append-profile="$append_profile")"

  sft_assert_contains "$profile" "#safehouse-test-id:terminal-deny-git-hooks#"
  sft_assert_contains "$profile" "(deny file-write* (subpath \"${workspace_real}/.git/hooks\"))"
  sft_assert_order "$profile" "#safehouse-test-id:workdir-grant#" "#safehouse-test-id:terminal-deny-git-hooks#"
  sft_assert_order "$profile" "#safehouse-test-id:append-profile#" "#safehouse-test-id:terminal-deny-git-hooks#"
}

@test "[POLICY-ONLY] --enable=git-hooks-writable suppresses the git hooks deny rule" {
  local workspace_real profile

  workspace_real="$(realpath "$SAFEHOUSE_WORKSPACE")"

  profile="$(safehouse_profile --enable=git-hooks-writable)"

  sft_assert_not_contains "$profile" "terminal-deny-git-hooks"
  sft_assert_not_contains "$profile" "(deny file-write* (subpath \"${workspace_real}/.git/hooks\"))"
  sft_assert_contains "$profile" "#safehouse-test-id:terminal-deny-safehouse#"
}

@test "[POLICY-ONLY] git hooks deny rule is omitted when WORK_DIR is disabled" {
  local default_profile profile env_profile

  default_profile="$(safehouse_profile)"
  sft_assert_contains "$default_profile" "terminal-deny-git-hooks"

  profile="$(safehouse_profile --workdir=)"
  sft_assert_not_contains "$profile" "terminal-deny-git-hooks"

  env_profile="$(safehouse_profile_env SAFEHOUSE_WORKDIR= --)"
  sft_assert_not_contains "$env_profile" "terminal-deny-git-hooks"
}

@test "[POLICY-ONLY] symlinked --workdir resolves to the real path in the git hooks deny rule" {
  local target_real link_path profile

  target_real="$(realpath "$(sft_external_dir "git-hooks-symlink-target")")" || return 1
  link_path="$(sft_workspace_path "linked-workdir")"
  ln -s "$target_real" "$link_path" || return 1

  profile="$(safehouse_profile --workdir="$link_path")"

  sft_assert_contains "$profile" "(deny file-write* (subpath \"${target_real}/.git/hooks\"))"
}

@test "[EXECUTION] default policy denies writing git hooks and still allows git config, add, and commit" {
  local repo hook_path commit_subject

  sft_require_cmd_or_skip git

  repo="$(sft_external_dir "git-hooks-commit")" || return 1
  git -C "$repo" init -q || return 1
  hook_path="${repo}/.git/hooks/post-commit"

  safehouse_denied_in_dir "$repo" -- /bin/sh -c "printf '#!/bin/sh\necho HOOK RAN\n' > .git/hooks/post-commit && chmod +x .git/hooks/post-commit"
  sft_assert_path_absent "$hook_path"

  safehouse_ok_in_dir "$repo" -- /bin/sh -c "git config user.name test && git config user.email test@example.com && printf 'tracked\n' > tracked.txt && git add tracked.txt && git commit -q -m initial"

  commit_subject="$(git -C "$repo" log -1 --format=%s)"
  [ "$commit_subject" = "initial" ]
  sft_assert_file_exists "${repo}/.git/index"
}

@test "[EXECUTION] --enable=git-hooks-writable allows writing git hooks" {
  local repo hook_path

  sft_require_cmd_or_skip git

  repo="$(sft_external_dir "git-hooks-enable")" || return 1
  git -C "$repo" init -q || return 1
  hook_path="${repo}/.git/hooks/post-commit"

  safehouse_ok_in_dir "$repo" --enable=git-hooks-writable -- /bin/sh -c "printf '#!/bin/sh\necho HOOK RAN\n' > .git/hooks/post-commit && chmod +x .git/hooks/post-commit"

  sft_assert_file_contains "$hook_path" "HOOK RAN"
  [ -x "$hook_path" ]
}

@test "[EXECUTION] nested .git/hooks directories under the workdir remain writable" {
  local workspace_real profile nested_hook

  workspace_real="$(realpath "$SAFEHOUSE_WORKSPACE")"
  nested_hook="${workspace_real}/vendor/other/.git/hooks/post-commit"
  mkdir -p "$(dirname "$nested_hook")" || return 1

  profile="$(safehouse_profile)"
  sft_assert_contains "$profile" "(deny file-write* (subpath \"${workspace_real}/.git/hooks\"))"
  sft_assert_not_contains "$profile" "(deny file-write* (subpath \"${workspace_real}/vendor/other/.git/hooks\"))"

  safehouse_ok -- /bin/sh -c "printf '#!/bin/sh\n' > '${nested_hook}' && chmod +x '${nested_hook}'"

  sft_assert_file_contains "$nested_hook" "#!/bin/sh"
}

@test "[EXECUTION] linked git worktrees still commit with the git hooks deny rule present" {
  local fixture_root main_repo linked_worktree linked_real profile commit_subject

  sft_require_cmd_or_skip git

  fixture_root="$(sft_external_dir "git-hooks-worktree")" || return 1
  main_repo="${fixture_root}/main-repo"
  linked_worktree="${fixture_root}/feature-worktree"

  mkdir -p "$main_repo" || return 1
  git -C "$main_repo" init -q || return 1
  git -C "$main_repo" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m init || return 1
  git -C "$main_repo" worktree add -q -b feature "$linked_worktree" || return 1
  linked_real="$(realpath "$linked_worktree")"

  profile="$(safehouse_profile_in_dir "$linked_worktree")"
  sft_assert_contains "$profile" "(deny file-write* (subpath \"${linked_real}/.git/hooks\"))"

  safehouse_ok_in_dir "$linked_worktree" -- /bin/sh -c "git config user.name test && git config user.email test@example.com && git commit -q --allow-empty -m linked-commit"

  commit_subject="$(git -C "$linked_worktree" log -1 --format=%s)"
  [ "$commit_subject" = "linked-commit" ]
}
