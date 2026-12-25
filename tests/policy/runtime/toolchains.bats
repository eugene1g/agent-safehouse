#!/usr/bin/env bats
# bats file_tags=suite:policy
#
# Toolchain smoke tests.
# Verifies that common developer toolchains work inside the default sandbox.
#
load ../../test_helper.bash

@test "[POLICY-ONLY] default profile includes the Java toolchain source" { # https://github.com/eugene1g/agent-safehouse/issues/10
  local profile
  profile="$(safehouse_profile)"

  sft_assert_includes_source "$profile" "30-toolchains/java.sb"
}

@test "[POLICY-ONLY] default profile includes the always-on toolchain catalog" {
  local profile toolchain
  local -a toolchains=(apple-toolchain-core bun deno elixir go java node perl php python ruby runtime-managers rust)

  profile="$(safehouse_profile)"

  for toolchain in "${toolchains[@]}"; do
    sft_assert_includes_source "$profile" "30-toolchains/${toolchain}.sb"
  done
}

@test "[EXECUTION] Python multiprocessing can create a semaphore inside the sandbox" { # https://github.com/danra/chopi/issues/8
  sft_require_cmd_or_skip python3

  safehouse_ok -- /usr/bin/python3 -c 'import multiprocessing; multiprocessing.Semaphore(); print("OK")'
}

@test "[POLICY-ONLY] node toolchain grants fnm metadata traversal" { # issue #13
  local profile
  profile="$(safehouse_profile)"

  sft_assert_contains "$profile" "(home-literal \"/.local/state\")"
  sft_assert_contains "$profile" "(home-subpath \"/.local/state/fnm_multishells\")"
  sft_assert_contains "$profile" "(home-literal \"/Library/Application Support\")"
}

@test "[POLICY-ONLY] node toolchain grants the fnm runtime install roots" { # issue #13
  local profile
  profile="$(safehouse_profile)"

  sft_assert_contains "$profile" "(home-subpath \"/.local/share/fnm\")"
  sft_assert_contains "$profile" "(home-subpath \"/Library/Application Support/fnm\")"
}

@test "[POLICY-ONLY] node toolchain grants npm global packages directory" {
  local profile
  profile="$(safehouse_profile)"
  
  sft_assert_contains "$profile" "(home-subpath \"/.local/lib/node_modules\")"
}

@test "[POLICY-ONLY] node toolchain grants aube package manager paths" { # https://github.com/aubepkg/aube
  local profile
  profile="$(safehouse_profile)"

  sft_assert_contains "$profile" "(home-subpath \"/.config/aube\")"
  sft_assert_contains "$profile" "(home-subpath \"/.local/share/aube\")"
  sft_assert_contains "$profile" "(home-subpath \"/.cache/aube\")"
  sft_assert_contains "$profile" "(home-subpath \"/Library/Caches/aube\")"
}

@test "[POLICY-ONLY] node toolchain grants file-read* file-write* to fnm_multishells" { # issue #111
  local profile
  profile="$(safehouse_profile)"
  
  sft_assert_contains "$profile" "(home-subpath \"/.local/state/fnm_multishells\")"
}

@test "[POLICY-ONLY] apple toolchain core includes the curated CLT aliases used by common builds" { # https://github.com/eugene1g/agent-safehouse/issues/57
  local profile binary
  local -a binaries=(c++ cc g++ ranlib c++filt gcov lorder nm objdump otool size)

  profile="$(safehouse_profile)"

  for binary in "${binaries[@]}"; do
    sft_assert_contains "$profile" "(literal \"/Library/Developer/CommandLineTools/usr/bin/${binary}\")"
  done
}

@test "[EXECUTION] java compiles and runs a class inside the sandbox" { # https://github.com/eugene1g/agent-safehouse/issues/10
  sft_require_cmd_or_skip java
  sft_require_cmd_or_skip javac

  local src java_bin javac_bin java_home
  src="$(sft_workspace_path "Hello.java")" || return 1
  java_home="${JAVA_HOME:-}"
  if [[ -z "${java_home}" ]]; then
    java_home="$(/usr/libexec/java_home 2>/dev/null || true)"
  fi
  if [[ -n "${java_home}" ]] && [[ -x "${java_home}/bin/java" ]] && [[ -x "${java_home}/bin/javac" ]]; then
    java_bin="${java_home}/bin/java"
    javac_bin="${java_home}/bin/javac"
  else
    sft_command_path_or_skip java_bin java
    sft_command_path_or_skip javac_bin javac
  fi
  # macOS ships /usr/bin/java and javac stubs that exist without any JDK
  # installed and exit non-zero; those mean "not installed", so skip.
  "$java_bin" -version >/dev/null 2>&1 || skip "no usable java (the macOS stub is present, but no JDK is installed)"
  "$javac_bin" -version >/dev/null 2>&1 || skip "no usable javac (the macOS stub is present, but no JDK is installed)"
  printf 'public class Hello { public static void main(String[] a) { System.out.println("sandboxed-java"); } }\n' > "$src"

  run /bin/sh -c 'cd "$1" && "$2" Hello.java && "$3" Hello' _ "$SAFEHOUSE_WORKSPACE" "$javac_bin" "$java_bin"
  if [[ "$status" -ne 0 ]] || [[ "$output" != *"sandboxed-java"* ]]; then
    sft_precheck_failed "java toolchain" "${output:-}"
  fi

  safehouse_ok -- /bin/sh -c 'cd "$1" && "$2" Hello.java && "$3" Hello' _ "$SAFEHOUSE_WORKSPACE" "$javac_bin" "$java_bin"
}

@test "[EXECUTION] make builds a target inside the sandbox" { # https://github.com/eugene1g/agent-safehouse/issues/18
  sft_require_cmd_or_skip make

  local makefile output_file
  makefile="$(sft_workspace_path "Makefile")" || return 1
  output_file="$(sft_workspace_path "result.txt")" || return 1

  printf 'all:\n\t@printf "%%s" "make-ok" > result.txt\n' > "$makefile"

  safehouse_ok -- /bin/sh -c "cd '$SAFEHOUSE_WORKSPACE' && make"
  sft_assert_file_content "$output_file" "make-ok"
}

@test "[EXECUTION] clang compiles and runs a binary inside the sandbox" { # https://github.com/eugene1g/agent-safehouse/issues/26
  sft_require_cmd_or_skip clang

  local src bin
  src="$(sft_workspace_path "hello.c")" || return 1
  bin="$(sft_workspace_path "hello")" || return 1

  printf '#include <stdio.h>\nint main(void) { puts("sandboxed-c"); return 0; }\n' > "$src"

  safehouse_ok -- /bin/sh -c "cd '$SAFEHOUSE_WORKSPACE' && clang -o hello hello.c && ./hello"
}

@test "[EXECUTION] ar can build a static archive inside the sandbox" { # https://github.com/eugene1g/agent-safehouse/issues/57
  sft_require_cmd_or_skip ar
  sft_require_cmd_or_skip clang

  local src obj archive ar_bin clang_bin
  src="$(sft_workspace_path "archive.c")" || return 1
  obj="$(sft_workspace_path "archive.o")" || return 1
  archive="$(sft_workspace_path "libarchive.a")" || return 1
  sft_command_path_or_skip ar_bin ar
  sft_command_path_or_skip clang_bin clang

  printf 'int archive_symbol(void) { return 57; }\n' > "$src"

  run /bin/sh -c 'cd "$1" && "$2" -c archive.c -o archive.o && "$3" rcs libarchive.a archive.o && test -f libarchive.a' _ "$SAFEHOUSE_WORKSPACE" "$clang_bin" "$ar_bin"
  if [[ "$status" -ne 0 ]]; then
    sft_precheck_failed "archive toolchain" "${output:-}"
  fi

  safehouse_ok -- /bin/sh -c 'cd "$1" && "$2" -c archive.c -o archive.o && "$3" rcs libarchive.a archive.o && test -f libarchive.a' _ "$SAFEHOUSE_WORKSPACE" "$clang_bin" "$ar_bin"
  sft_assert_file_exists "$obj"
  sft_assert_file_exists "$archive"
}

@test "[EXECUTION] cargo builds a Rust static library inside the sandbox" { # https://github.com/eugene1g/agent-safehouse/issues/57
  sft_require_cmd_or_skip cargo

  local cargo_toml src_dir lib_rs archive cargo_bin
  cargo_toml="$(sft_workspace_path "Cargo.toml")" || return 1
  src_dir="$(sft_workspace_path "src")" || return 1
  lib_rs="$(sft_workspace_path "src/lib.rs")" || return 1
  archive="$(sft_workspace_path "target/debug/librust_staticlib_smoke.a")" || return 1
  sft_command_path_or_skip cargo_bin cargo

  mkdir -p "$src_dir" || return 1
  printf '[package]\nname = "rust_staticlib_smoke"\nversion = "0.1.0"\nedition = "2021"\n\n[lib]\ncrate-type = ["staticlib"]\n' > "$cargo_toml"
  printf '#[no_mangle]\npub extern "C" fn rust_staticlib_smoke() -> i32 { 57 }\n' > "$lib_rs"

  # rustup-managed cargo resolves toolchains relative to HOME, so use the host
  # home for both the precheck and the sandboxed execution path.
  run env HOME="$SAFEHOUSE_HOST_HOME" /bin/sh -c 'cd "$1" && "$2" build --quiet && test -f target/debug/librust_staticlib_smoke.a' _ "$SAFEHOUSE_WORKSPACE" "$cargo_bin"
  if [[ "$status" -ne 0 ]]; then
    sft_precheck_failed "rust toolchain" "${output:-}"
  fi

  HOME="$SAFEHOUSE_HOST_HOME" safehouse_ok -- /bin/sh -c 'cd "$1" && "$2" build --quiet && test -f target/debug/librust_staticlib_smoke.a' _ "$SAFEHOUSE_WORKSPACE" "$cargo_bin"
  sft_assert_file_exists "$archive"
}

@test "[EXECUTION] git initializes a repo and commits inside the sandbox" {
  sft_require_cmd_or_skip git

  # `.git/hooks` writes are denied by default, and `git init` at the workdir root
  # copies template hooks into `.git/hooks`. Enable writes there for this test.
  safehouse_ok --enable=git-hooks-writable -- /bin/sh -c "cd '$SAFEHOUSE_WORKSPACE' && git init && git config user.email test@test && git config user.name test && printf x > f && git add f && git commit -m init"
}

@test "[EXECUTION] node child processes can resolve npm through fnm multishell PATH entries" { # issue #13
  sft_require_cmd_or_skip node

  local node_bin blocked_parent blocked_root blocked_bin fallback_bin
  node_bin="$(env HOME="$SAFEHOUSE_HOST_HOME" PATH="$SAFEHOUSE_HOST_PATH" node -p 'process.execPath')" || sft_precheck_failed "node"
  case "$node_bin" in
    /opt/*|/usr/*|/bin/*|/sbin/*|\
    "${SAFEHOUSE_HOST_HOME}"/.local/share/fnm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.local/share/mise/*|\
    "${SAFEHOUSE_HOST_HOME}"/Library/pnpm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.nvm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.fnm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.asdf/*)
      ;;
    *)
      skip "node path is not in a supported safehouse location: ${node_bin}"
      ;;
  esac
  blocked_parent="${SAFEHOUSE_HOST_HOME}/.local/state/fnm_multishells"
  mkdir -p "$blocked_parent" || return 1
  blocked_root="$(mktemp -d "${blocked_parent}/safehouse-bats-fnm.XXXXXX")" || return 1
  blocked_bin="${blocked_root}/bin"
  fallback_bin="$(sft_workspace_path "fallback-bin")" || return 1
  mkdir -p "$blocked_bin" "$fallback_bin" || return 1

  ln -sf /usr/bin/true "${blocked_bin}/npm" || return 1
  printf '#!/bin/sh\nprintf "fallback-npm\\n"\n' > "${fallback_bin}/npm"
  chmod 755 "${fallback_bin}/npm" || return 1

  run env HOME="$SAFEHOUSE_HOST_HOME" PATH="${blocked_bin}:${fallback_bin}:/usr/bin:/bin:/usr/sbin:/sbin" \
    "$node_bin" -e 'const {spawnSync}=require("node:child_process"); const r=spawnSync("npm", [], {stdio: "ignore"}); if (r.error) { console.error(r.error.code || r.error.message); process.exit(1); } process.exit(r.status ?? 1);'
  if [[ "$status" -ne 0 ]]; then
    rm -rf -- "$blocked_root"
    sft_precheck_failed "node" "${output:-}"
  fi

  run env HOME="$SAFEHOUSE_HOST_HOME" PATH="${blocked_bin}:${fallback_bin}:/usr/bin:/bin:/usr/sbin:/sbin" \
    "$DIST_SAFEHOUSE" -- "$node_bin" -e 'const {spawnSync}=require("node:child_process"); const r=spawnSync("npm", [], {stdio: "ignore"}); if (r.error) { console.error(r.error.code || r.error.message); process.exit(1); } process.exit(r.status ?? 1);'
  rm -rf -- "$blocked_root"
  [ "$status" -eq 0 ]
}

@test "[EXECUTION] node reproduces the macOS fnm parent traversal failure when app-support metadata is denied" { # issue #13
  local node_bin node_prefix entrypoint deny_overlay
  node_bin="$(sft_supported_node_bin_or_skip)" || return 1
  node_prefix="$(sft_node_install_prefix "$node_bin")" || return 1
  entrypoint="$(sft_setup_fnm_macos_entrypoint_fixture)" || return 1
  deny_overlay="$(sft_write_fnm_app_support_metadata_deny_overlay)" || return 1

  run env HOME="$HOME" "$node_bin" "$entrypoint"
  if [[ "$status" -ne 0 ]] || [[ "$output" != "fnm-app-support-ok" ]]; then
    sft_precheck_failed "node" "${output:-}"
  fi

  run env HOME="$HOME" "$DIST_SAFEHOUSE" --add-dirs-ro="$node_prefix" --append-profile="$deny_overlay" -- "$node_bin" "$entrypoint"
  [ "$status" -ne 0 ]
  [[ "$output" == *"EPERM"* ]]
  [[ "$output" == *"Library/Application Support"* ]]
}

@test "[EXECUTION] node can execute a script from the macOS fnm install root under the default policy" { # issue #13
  local node_bin node_prefix entrypoint
  node_bin="$(sft_supported_node_bin_or_skip)" || return 1
  node_prefix="$(sft_node_install_prefix "$node_bin")" || return 1
  entrypoint="$(sft_setup_fnm_macos_entrypoint_fixture)" || return 1

  run env HOME="$HOME" "$node_bin" "$entrypoint"
  if [[ "$status" -ne 0 ]] || [[ "$output" != "fnm-app-support-ok" ]]; then
    sft_precheck_failed "node" "${output:-}"
  fi

  run env HOME="$HOME" "$DIST_SAFEHOUSE" --add-dirs-ro="$node_prefix" -- "$node_bin" "$entrypoint"
  [ "$status" -eq 0 ]
  [ "$output" = "fnm-app-support-ok" ]
}

@test "[EXECUTION] node child processes can resolve npm root -g through a real fnm multishell PATH entry" { # issue #13
  sft_require_cmd_or_skip fnm
  sft_require_cmd_or_skip node

  local host_path node_bin npm_path expected_root
  host_path="$SAFEHOUSE_HOST_PATH"

  run env HOME="$SAFEHOUSE_HOST_HOME" PATH="$host_path" /bin/sh -c 'command -v npm'
  if [[ "$status" -ne 0 ]]; then
    skip "npm is not available in the host environment"
  fi
  npm_path="$output"

  case "$npm_path" in
    "${SAFEHOUSE_HOST_HOME}"/.local/state/fnm_multishells/*/bin/npm)
      ;;
    *)
      skip "npm is not resolving through a real fnm multishell PATH entry"
      ;;
  esac

  node_bin="$(env HOME="$SAFEHOUSE_HOST_HOME" PATH="$host_path" node -p 'process.execPath')" || sft_precheck_failed "node"

  run env HOME="$SAFEHOUSE_HOST_HOME" PATH="$host_path" \
    "$node_bin" -e 'const {spawnSync}=require("node:child_process"); const r=spawnSync("npm", ["root", "-g"], {encoding: "utf8"}); if (r.error) { console.error(r.error.code || r.error.message); process.exit(1); } process.stdout.write((r.stdout || "").trim()); process.exit(r.status ?? 1);'
  if [[ "$status" -ne 0 ]]; then
    sft_precheck_failed "fnm-backed npm root -g" "${output:-}"
  fi
  expected_root="$output"

  run env HOME="$SAFEHOUSE_HOST_HOME" PATH="$host_path" \
    "$DIST_SAFEHOUSE" -- "$node_bin" -e 'const {spawnSync}=require("node:child_process"); const r=spawnSync("npm", ["root", "-g"], {encoding: "utf8"}); if (r.error) { console.error(r.error.code || r.error.message); process.exit(1); } process.stdout.write((r.stdout || "").trim()); process.exit(r.status ?? 1);'
  [ "$status" -eq 0 ]
  [ "$output" = "$expected_root" ]
}

@test "[EXECUTION] aube installs and runs a local dependency inside the sandbox" { # https://github.com/aubepkg/aube
  sft_require_cmd_or_skip aube
  sft_require_cmd_or_skip node

  local aube_bin node_bin node_dir project_dir sandbox_home
  sft_command_path_or_skip aube_bin aube
  node_bin="$(env HOME="$SAFEHOUSE_HOST_HOME" PATH="$SAFEHOUSE_HOST_PATH" node -p 'process.execPath')" || sft_precheck_failed "node"
  node_dir="$(dirname "$node_bin")"
  project_dir="$(sft_workspace_path "aube-project")" || return 1

  run env HOME="$SAFEHOUSE_HOST_HOME" "$aube_bin" --version
  [ "$status" -eq 0 ] || sft_precheck_failed "aube" "$output"

  # Keep the default fake HOME for globally installed tools. A toolchain
  # installed under the host home (mise/asdf) is only readable when the sandbox
  # HOME is the host home, since the policy resolves home grants against HOME.
  sandbox_home="$HOME"
  case "$aube_bin" in "$SAFEHOUSE_HOST_HOME"/*) sandbox_home="$SAFEHOUSE_HOST_HOME" ;; esac
  case "$node_bin" in "$SAFEHOUSE_HOST_HOME"/*) sandbox_home="$SAFEHOUSE_HOST_HOME" ;; esac

  # Create the XDG roots aube writes under, as a real home would have them,
  # since the sandbox cannot create an XDG root itself.
  if [[ "$sandbox_home" != "$SAFEHOUSE_HOST_HOME" ]]; then
    sft_create_xdg_home_dirs "$sandbox_home" || return 1
  fi

  mkdir -p "${project_dir}/local-dep" || return 1
  printf '%s\n' '{"name":"local-dep","version":"1.0.0","main":"index.js"}' > "${project_dir}/local-dep/package.json"
  printf 'module.exports = "sandboxed-aube-ok";\n' > "${project_dir}/local-dep/index.js"
  printf 'console.log(require("local-dep"));\n' > "${project_dir}/smoke.js"
  cat > "${project_dir}/package.json" <<'JSON'
{
  "name": "aube-smoke",
  "version": "1.0.0",
  "private": true,
  "scripts": { "smoke": "node smoke.js" },
  "dependencies": { "local-dep": "file:./local-dep" }
}
JSON

  cd "$project_dir" || return 1

  # The file: dependency resolves without the registry, so the install stays
  # offline and exercises aube's store and virtual-store writes.
  run env HOME="$sandbox_home" PATH="${node_dir}:$PATH" \
    "$DIST_SAFEHOUSE" -- "$aube_bin" install --offline
  [ "$status" -eq 0 ]

  run env HOME="$sandbox_home" PATH="${node_dir}:$PATH" \
    "$DIST_SAFEHOUSE" -- "$aube_bin" run smoke
  [ "$status" -eq 0 ]
  [[ "$output" == *"sandboxed-aube-ok"* ]]
}

@test "[EXECUTION] bundler can read the macOS system default gemspec catalog inside the sandbox" {
  sft_require_cmd_or_skip bundle
  sft_require_cmd_or_skip ruby

  run /bin/sh -c 'bundle --version && ruby -e '\''require "bundler"; puts Bundler::VERSION'\'''
  if [[ "$status" -ne 0 ]]; then
    sft_precheck_failed "bundler" "${output:-}"
  fi

  safehouse_ok -- /bin/sh -c 'bundle --version && ruby -e '\''require "bundler"; puts Bundler::VERSION'\'''
}

sft_supported_node_bin_or_skip() {
  sft_require_cmd_or_skip node

  local node_bin
  node_bin="$(env HOME="$SAFEHOUSE_HOST_HOME" PATH="$SAFEHOUSE_HOST_PATH" node -p 'process.execPath')" || sft_precheck_failed "node"
  case "$node_bin" in
    /opt/*|/usr/*|/bin/*|/sbin/*|\
    "${SAFEHOUSE_HOST_HOME}"/.local/share/fnm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.local/share/mise/*|\
    "${SAFEHOUSE_HOST_HOME}"/Library/pnpm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.nvm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.fnm/*|\
    "${SAFEHOUSE_HOST_HOME}"/.asdf/*)
      ;;
    *)
      skip "node path is not in a supported safehouse location: ${node_bin}"
      ;;
  esac

  printf '%s\n' "$node_bin"
}

# Prints the install prefix of a node binary at <prefix>/bin/node.
# Fails if cannot determine prefix.
# 
# Tests that launch node under the fake HOME should grant this prefix with
# --add-dirs-ro so a node installed under the host HOME (nvm, fnm, ...) can
# load inside the sandbox.
sft_node_install_prefix() {
  local node_bin="$1"
  local node_prefix="${node_bin%/bin/node}"

  if [[ "$node_prefix" == "$node_bin" ]]; then
    printf 'node binary is not at <prefix>/bin/node: %s\n' "$node_bin" >&2
    return 1
  fi
  printf '%s\n' "$node_prefix"
}

sft_setup_fnm_macos_entrypoint_fixture() {
  local fnm_root entrypoint

  fnm_root="${HOME}/Library/Application Support/fnm"
  entrypoint="${fnm_root}/safehouse-fnm-macos-entry.js"
  mkdir -p "$fnm_root" || return 1
  printf 'process.stdout.write("fnm-app-support-ok\\n")\n' > "$entrypoint"

  printf '%s\n' "$entrypoint"
}

sft_write_fnm_app_support_metadata_deny_overlay() {
  local overlay_path

  overlay_path="$(sft_workspace_path "deny-app-support-metadata.sb")" || return 1
  printf '%s\n' '(deny file-read-metadata (home-literal "/Library/Application Support"))' > "$overlay_path"

  printf '%s\n' "$overlay_path"
}
