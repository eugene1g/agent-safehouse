# Usage

## Common Patterns

```bash
# Run Claude in the current directory
safehouse claude --dangerously-skip-permissions

# Grant extra writable directories
safehouse --add-dirs=/tmp/scratch:/data/shared -- claude --dangerously-skip-permissions

# Grant read-only reference directories
safehouse --add-dirs-ro=/repos/shared-lib -- aider

# Grant a single read-only file (for example a global gitignore)
safehouse --add-dirs-ro=~/.gitignore -- claude --dangerously-skip-permissions

# Append custom policy rules (loaded last)
safehouse --append-profile=/path/to/local-overrides.sb -- claude --dangerously-skip-permissions

# Trust and load <workdir>/.safehouse
safehouse --trust-workdir-config aider

# Override workdir
safehouse --workdir=/tmp/scratch -- claude --dangerously-skip-permissions

# Disable automatic workdir grants; use only explicit grants
safehouse --workdir= --add-dirs-ro=/repos/shared-lib --add-dirs=/tmp/scratch -- aider

# Launch from a nested folder but grant the enclosing repo explicitly
cd ~/src/monorepo/apps/agent
safehouse --add-dirs=~/src/monorepo claude --dangerously-skip-permissions

# Pre-grant a stable worktree root for future cross-worktree read context without restarting
safehouse --add-dirs-ro=~/worktrees -- claude --dangerously-skip-permissions
```

By default, Safehouse keeps the selected workdir at the exact directory where you launch it. If you start inside `~/src/monorepo/apps/agent`, that directory becomes the default read/write grant even when `~/src/monorepo` is a Git repo. This avoids accidentally widening access when a larger repo or home-directory Git tree lives above the folder you actually want to sandbox.

If you intentionally want broader repo access from a nested launch, grant it explicitly with `--add-dirs=/path/to/repo` for read/write access or `--add-dirs-ro=/path/to/repo` for read-only context.

## Config via Environment Variables

```bash
# Equivalent to --add-dirs-ro and --add-dirs flags
SAFEHOUSE_ADD_DIRS_RO=/repos/shared-lib SAFEHOUSE_ADD_DIRS=/tmp/scratch safehouse aider

# Workdir override via env
SAFEHOUSE_WORKDIR=/tmp/scratch safehouse claude --dangerously-skip-permissions
```

## Trusted Workdir Config Example

```bash
cat > .safehouse <<'EOF'
add-dirs-ro=/repos/shared-lib
add-dirs=/tmp/scratch
EOF
safehouse --trust-workdir-config aider
```

## Optional Integrations

```bash
# Docker socket access
safehouse --enable=docker -- docker ps

# kubectl config/cache + krew paths
safehouse --enable=kubectl -- kubectl get pods -A

# Shell startup file reads
safehouse --enable=shell-init -- claude --dangerously-skip-permissions

# Browser native messaging manifests + extension detection (not browsing data)
safehouse --enable=browser-native-messaging -- codex

# Host process enumeration/signalling for local debugging
safehouse --enable=process-control -- claude --dangerously-skip-permissions

# LLDB/debugger allowances for agent-driven native debugging
safehouse --enable=lldb -- claude --dangerously-skip-permissions

# Cold-start VS Code for Claude's Ctrl+G external-editor handoff
safehouse --enable=vscode -- claude --dangerously-skip-permissions

# Full Xcode developer roots plus DerivedData / CoreSimulator state
safehouse --enable=xcode -- xcodebuild -scheme MyApp build

# Broad read-only visibility across /
safehouse --enable=wide-read -- claude --dangerously-skip-permissions

```

Common Apple shimmed tools such as `/usr/bin/git`, `/usr/bin/make`, and `/usr/bin/clang` are covered by the default `apple-toolchain-core` toolchain profile.

Before using `--enable=shell-init`, audit shell startup/config files for credentials or tokens exported into the environment. Agents may inherit values set by files such as `.zshrc`, `.bashrc`, `.bash_profile`, and fish config.

`--enable=lldb` opens the sandbox side for LLDB/debugger workflows, but macOS can still deny attach to protected or non-debuggable targets.

`--enable=xcode` is for Xcode builds, simulator/device tooling, and per-user Xcode state. It does not grant debugger task-port access; keep `--enable=lldb` separate for real debugger sessions.

For Claude's external-editor handoff (`Ctrl+G`) with VS Code:

- Reusing an already-running unsandboxed VS Code or VS Code Insiders instance requires `--enable=launch-services`, as in `safehouse --enable=launch-services -- claude ...`. That flag lets the sandboxed process start ANY application outside the sandbox, so enable it deliberately.
- If VS Code is not already running, use `--enable=vscode` so Safehouse can cold-start it.
- The explicit `--enable=vscode` cold-start path launches a separate Safehouse-managed VS Code profile for the temporary Claude prompt editor, so it does not reuse your normal VS Code settings, extensions, or recently-opened list.
- If you already set `EDITOR` or `VISUAL`, Safehouse passes that through by default and skips its Claude-specific VS Code fallback shim.

## Antigravity CLI

Run `agy` once outside Safehouse before using it inside Safehouse.
On first run `agy` creates its default project, which is read-only inside Safehouse.
Without that project, every prompt fails with "failed to get/create default project".

1. Run `agy` outside Safehouse, and quit when it asks you to sign in.
2. Run `safehouse -- agy`, and sign in there.

If you already signed in outside Safehouse, `agy` will ask you to sign in again
inside Safehose. Sign-ins outside Safehouse are stored in the macOS keychain,
which Safehouse does not let `agy` access. Avoid working around this with 
`--enable=keychain`, because that grants read/write access to your entire keychain.

## Codex

For Codex versions with a shared background app server, pass `--no-daemon` so
the TUI and its app server stay inside the same Safehouse sandbox. Shared daemon
startup invokes macOS's setuid `/bin/ps`, which cannot execute inside a Seatbelt
sandbox.

```bash
safehouse -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox
```

## Git Worktrees

When the selected workdir resolves to a Git worktree root, Safehouse automatically grants read/write access to the shared Git common dir when that metadata lives outside the selected workdir.

Safehouse also snapshots the current worktree set and grants read-only access to the other existing worktree paths for that repo.

This is decided when Safehouse starts the wrapped process. If you create new worktrees later, the already-running sandbox does not gain access to those new paths automatically.

If your worktrees are always created under a stable folder such as `~/worktrees/project-name`, grant that parent up front. Use `--add-dirs-ro` for the same cross-worktree read behavior without restarting, or `--add-dirs` if you intentionally want write access too:

```bash
safehouse --add-dirs-ro=~/worktrees/project-name -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox
```

## Default HOME Behavior

Safehouse does not grant recursive `$HOME` reads by default.

What it does grant by default is narrower:

- metadata-only access to `/`, the path to `$HOME`, and `$HOME` itself so runtimes can probe explicitly allowed home-scoped paths
- directory-root reads for `~/.config` and `~/.cache`
- a few explicit home-scoped config paths from always-on profiles, such as git/ssh metadata and shared agent instruction folders

So `stat "$HOME"` can succeed while `ls "$HOME"` and `cat ~/secret.txt` still fail unless another rule grants the path.

If you want to tighten the default home allowances further, use `--append-profile`; appended profiles load last, so final deny rules there can narrow earlier defaults.

## Environment Modes

```bash
# Full inherited environment pass-through
safehouse --env -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox

# Named env pass-through
safehouse --env-pass=OPENAI_API_KEY,ANTHROPIC_API_KEY -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox

# Source env values from file on top of sanitized defaults
safehouse --env=./agent.env -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox

# Combine file + named pass-through (named vars win)
safehouse --env=./agent.env --env-pass=OPENAI_API_KEY -- codex --no-daemon --dangerously-bypass-approvals-and-sandbox

# Inject a one-off child env value without inheriting the full host env
safehouse -- MYVAR=123 printenv MYVAR
```

## Electron Apps

Known app bundles are auto-detected from the command path. In practice, Claude
Desktop, Visual Studio Code, and Cursor usually do not need `--enable=electron`.
Claude Desktop also picks up its shared `claude-code` profile transitively.
Launch with `--no-sandbox`:

```bash
safehouse -- /Applications/Claude.app/Contents/MacOS/Claude --no-sandbox
safehouse -- "/Applications/Visual Studio Code.app/Contents/MacOS/Electron" --no-sandbox
safehouse -- /Applications/Cursor.app/Contents/MacOS/Cursor --no-sandbox
```

For VS Code as a multi-agent host:

```bash
safehouse --workdir=~/server --enable=all-agents,wide-read -- "/Applications/Visual Studio Code.app/Contents/MacOS/Electron" --no-sandbox
```

Troubleshooting: `forbidden-sandbox-reinit` or `sandbox initialization failed: Operation not permitted` usually means nested sandbox re-init was attempted; launch with `--no-sandbox`.

Use `--enable=electron` explicitly only for unknown/custom Electron apps or when
you need Electron allowances without launching a concrete app binary.

## Chromium / Playwright

Use `--enable=chromium-full` when a launcher needs the system Google Chrome
bundle or Chrome for Testing bundle under Safehouse, or when a CDP client
such as browser-harness needs to find an already-running Chrome or
Microsoft Edge.

Use `--enable=chromium-headless` for headless Chromium/Chrome workflows.
You must also configure Chromium/Chrome to launch with `--no-sandbox` to prevent
it from attempting to create a nested sandbox inside of Safehouse's, which will
fail.

Use `--enable=playwright-chrome` when Playwright is launching Chrome-family
channels and Safehouse should inject `PLAYWRIGHT_MCP_SANDBOX=false` alongside
the full Chrome policy allowances.

If browser logs still show `sandbox initialization failed: Operation not
permitted`, or Chromium reports a `sandbox_exec` error, Chrome is trying to
re-initialize its own inner Seatbelt sandbox. That is not fixable with extra
Safehouse allow rules; pass `--no-sandbox` to the browser launch layer (or
configure your Playwright launcher to add `--no-sandbox` for Chrome channels).

### agent-browser

Use `--enable=agent-browser` to run the `agent-browser` CLI.
You must also configure Chromium/Chrome to launch with `--no-sandbox` when
opening the first page of a session, which launches Chrome:

```bash
safehouse --enable=agent-browser -- agent-browser open https://example.com --args --no-sandbox
```

When a sandboxed agent runs `agent-browser` itself, set `AGENT_BROWSER_ARGS` so
that the agent doesn't need to remember the flag:

```bash
safehouse --enable=agent-browser -- AGENT_BROWSER_ARGS=--no-sandbox claude --dangerously-skip-permissions
```

Without `--no-sandbox`, `agent-browser` fails with
`Auto-launch failed: CDP response channel closed`.

## Inspect Policy Output

```bash
# Print policy content
safehouse --stdout

# Explain effective workdir/grants/profile selection
safehouse --explain --stdout
```
