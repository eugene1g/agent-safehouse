# Options

## Core Flags

| Flag | Description |
|------|-------------|
| `--add-dirs=PATHS` | Colon-separated file/directory paths to grant read/write |
| `--add-dirs-ro=PATHS` | Colon-separated file/directory paths to grant read-only |
| `--workdir=DIR` | Main directory to grant read/write (`--workdir=` disables automatic workdir grants) |
| `--trust-workdir-config` | Trust and load `<workdir>/.safehouse` in this session (`--trust-workdir-config=BOOL` also supported) |
| `--always-trust-workdir-config` | Trust and load `<workdir>/.safehouse` in this and future sessions (`--always-trust-workdir-config=BOOL` also supported) |
| `--allow-workdir-config-writes` | Skip the terminal deny-write rule for `<workdir>/.safehouse` (default: deny) |
| `--append-profile=PATH` | Append sandbox profile file after generated rules (repeatable) |
| `--allow-profile-writes` | Skip automatic deny-write rules for `--append-profile` files (default: deny) |
| `--enable=FEATURES` | Enable optional features (see list below) |
| `--env` | Pass the full inherited host env to the wrapped command, including secrets (incompatible with `--env-pass`) |
| `--env=FILE` | Start from sanitized env and source extra values from `FILE` |
| `--env-pass=NAMES` | Pass selected host env names on top of sanitized/env-file baseline |
| `--output=PATH` | Write policy to `PATH`; still executes the wrapped command when one is provided |
| `--stdout` | Print generated policy to stdout |
| `--explain` | Print effective workdir/grants/profile-selection summary to stderr |

## Optional `--enable` Features

- `agent-browser`
- `clipboard`
- `docker`
- `herdr`
- `kubectl`
- `launch-services`
- `keychain`
- `macos-gui`
- `audio`
- `microphone`
- `electron` (implies `gpu`, `macos-gui`)
- `chromium-headless` (implies `gpu`)
- `chromium-full` (implies `chromium-headless`)
- `playwright-chrome` (implies `chromium-full`, `chromium-headless`)
- `ssh`
- `gpg`
- `gpu` (pulled in transitively by `electron` and `chromium-headless`)
- `spotlight`
- `cleanshot`
- `1password`
- `cloud-credentials`
- `cloud-storage`
- `browser-native-messaging`
- `shell-init`
- `process-control`
- `lldb`
- `vscode`
- `xcode`
- `all-agents`
- `all-apps`
- `git-hooks-writable`
- `wide-read`

Common Apple shimmed developer tools such as `/usr/bin/git`, `/usr/bin/make`, and `/usr/bin/clang` are available by default via `profiles/30-toolchains/apple-toolchain-core.sb`; this is not an optional `--enable` feature.

`git-hooks-writable` allows writes to `<workdir>/.git/hooks`, which is denied by default so an agent cannot plant git hooks that run outside the sandbox on the next git command. The deny applies only when a workdir is selected and only to that workdir's `.git/hooks` subpath; ordinary git operations such as `git add` and `git commit` continue to write `.git` metadata normally.

`chromium-headless` and `chromium-full` grant Safehouse allowances for Chrome-family processes, but they do not disable Chromium's own inner Seatbelt sandbox. Pass `--no-sandbox` to Chromium/Chrome launch arguments whenever a browser process runs inside Safehouse. Without it, Chromium can fail with `sandbox_exec` or sandbox initialization errors before Safehouse allow rules matter.

`gpu` grants Metal shader compilation (`com.apple.MTLCompilerService`) and GPU IOKit user clients (`IOSurfaceRootUserClient`, `AGXDeviceUserClient`, and `AppleParavirtDeviceUserClient` for virtual GPUs in macOS VMs) without the full `electron` or `macos-gui` stack. Use it for GPU/Metal-only workloads; `electron` and `chromium-headless` pull it in transitively.

`keychain` is mainly for plugin or helper flows that need macOS credential access but are not auto-detected by a built-in Safehouse profile. For example, core `opencode` does not require keychain access, but plugin-based auth flows such as `opencode-claude-auth` can opt in with `--enable=keychain`.

Before using `--enable=shell-init`, audit shell startup/config files for credentials or tokens exported into the environment. Agents may inherit values set by files such as `.zshrc`, `.bashrc`, `.bash_profile`, and fish config.

`gpg` enables GPG commit signing. Start the `gpg-agent` (and `keyboxd` on GnuPG >= 2.4) outside the sandbox first, using `gpgconf --launch gpg-agent && gpgconf --launch keyboxd`. Then `git` inside the sandbox will be able to use `gpg` to sign commits.

`vscode` is explicit cold-start editor integration for Visual Studio Code. For Claude's external-editor handoff:

- Without `--enable=vscode`, Safehouse can only reuse an already-running VS Code or VS Code Insiders instance, and only when `--enable=launch-services` is also set, because the reuse handoff calls `open -b`.
- With `--enable=vscode`, Safehouse may cold-start an isolated VS Code editor window for the temp Claude prompt file.
- If `EDITOR` or `VISUAL` is already set, Safehouse leaves Claude's editor selection alone and does not inject the VS Code fallback shim.

## Parsing and Separator Behavior

- Path/feature flags accept both `--flag=value` and `--flag value`.
- Runtime env flags support `--env`, `--env=FILE`, and `--env-pass=NAME1,NAME2`.
- Flags are parsed before the first standalone `--`; args after `--` are passed through unchanged.
- Leading `NAME=VALUE` tokens after `--` are handled by the `/usr/bin/env -i` launcher and become child env assignments for the wrapped command.

## Execution Behavior

- No command args: generate policy and print policy file path.
- Command args provided: generate policy, then execute command under `sandbox-exec`.
- `--stdout`: print the policy text and do not execute the wrapped command.
- `--output=PATH`: write the generated policy to `PATH`; if a wrapped command is present, Safehouse still executes it.

## Workdir Selection

Safehouse resolves the effective workdir in this order:

1. `--workdir=DIR` (`--workdir=` disables the automatic workdir grant)
2. `SAFEHOUSE_WORKDIR` (`SAFEHOUSE_WORKDIR=` also disables the automatic workdir grant)
3. Otherwise the invocation directory

Safehouse does not walk up to an enclosing Git repo when choosing the default workdir. Launching from `repo/subdir` grants `repo/subdir`, not `repo/`. This keeps deeply nested folders scoped to the directory you actually started in, even when a much larger repo or a personal Git tree exists above it.

If you intentionally want broader repo access from a nested launch, grant it explicitly with `--add-dirs=/path/to/repo` for read/write access or `--add-dirs-ro=/path/to/repo` for read-only context.

When the effective workdir is a Git worktree root:

- If the current worktree uses a shared Git common dir outside the selected workdir, that common dir gets automatic read/write access.
- Safehouse snapshots the current worktree set at launch time and grants read-only access to the other existing linked worktree paths.
- That worktree snapshot is fixed for the lifetime of the running sandboxed process. New worktrees created after launch are not added automatically.
- If your worktrees live under a stable parent directory and you want future worktrees available without restarting the agent, grant that parent explicitly with `--add-dirs-ro=/path/to/worktrees-root` for the same read behavior, or `--add-dirs=/path/to/worktrees-root` if you intentionally want write access too.

Path grant merge order:

1. Trusted `<workdir>/.safehouse` (when trust is enabled)
2. `SAFEHOUSE_ADD_DIRS_RO` / `SAFEHOUSE_ADD_DIRS`
3. CLI `--add-dirs-ro` / `--add-dirs`

## Environment Variables

Safehouse sanitizes environment variables it passes through to commands by default, which is usually what you want. The default sanitized environment preserves a small terminal/editor baseline, including `TERM`, locale variables, `SDKROOT`, `EDITOR`, and `VISUAL`. It also cleans up the host `PATH`, dropping non-absolute paths and dropping any path `P` where a read of `P/<filename>` fails with a permission error (which break Node PATH lookups).

Less-sanitized alternatives:

- Add individual one-off environment variables using `NAME=VALUE` immediately after `--`. For example: `safehouse -- MYVAR=123 printenv MYVAR`.
- `--env-pass` / `SAFEHOUSE_ENV_PASS` adds a few specific variables from the host environment verbatim, leaving the rest of the environment variables sanitized.
- `--env` forwards the entire unsanitized host environment, including cloud credentials, API keys, and other secrets. Not recommended.

Additional environment variables that Safehouse recognizes:

- `SAFEHOUSE_ADD_DIRS_RO`: colon-separated read-only path grants
- `SAFEHOUSE_ADD_DIRS`: colon-separated read/write path grants
- `SAFEHOUSE_WORKDIR`: workdir override (`SAFEHOUSE_WORKDIR=` disables automatic grants)
- `SAFEHOUSE_TRUST_WORKDIR_CONFIG`: trust/load `<workdir>/.safehouse`
- `SAFEHOUSE_ENV_PASS`: comma-separated env names to pass through

## Optional Workdir Config

Path: `<workdir>/.safehouse`

Supported keys:

- `add-dirs-ro=PATHS` — colon-separated read-only path grants; repeatable
- `add-dirs=PATHS` — colon-separated read/write path grants; repeatable
- `enable=FEATURES` — same values as `--enable`; comma-separated, repeatable
- `append-profile=PATH` — path relative to the workdir or absolute; repeatable

By default this file is ignored. It is loaded only with `--trust-workdir-config` (or `SAFEHOUSE_TRUST_WORKDIR_CONFIG`).
Because the default workdir is the invocation directory, Safehouse does not auto-discover `.safehouse` files from enclosing Git repo roots when you launch from a nested subdirectory.
Trusted config parsing fails fast on malformed lines and unknown keys.

Workdir config `append-profile=` files are applied before CLI `--append-profile` files, so CLI flags always take final precedence.

## Trusted Workdirs File

Path: `~/.config/safehouse/trusted-workdirs`

Format: one absolute directory path per line; blank lines and `#` comments are ignored.

This file is written by `--always-trust-workdir-config`. To remove an entry, either run `safehouse --always-trust-workdir-config=false` from the directory or edit the file directly.

When the current workdir matches an entry in this file, `.safehouse` is automatically trusted without any flag on every invocation.

Trust precedence order (highest to lowest):

1. `--always-trust-workdir-config=true` (writes to file, trusts this session)
2. `--trust-workdir-config` (trusts this session only)
3. `SAFEHOUSE_TRUST_WORKDIR_CONFIG` env var
4. `~/.config/safehouse/trusted-workdirs` file match
5. Default (not trusted)

## `--env=FILE` Format

`FILE` is sourced by `/bin/bash` with `set -a`, so treat it as trusted shell input.

Typical shape:

```bash
OPENAI_API_KEY="sk-..."
ANTHROPIC_API_KEY="..."
export NO_BROWSER=true
PATH="/custom/bin:${PATH}"
```

Supports `export`, quoted values, blank lines, and comments.
