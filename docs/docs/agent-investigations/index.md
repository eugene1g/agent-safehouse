# Agent Investigations

Detailed sandbox analysis reports for every coding agent supported by Agent Safehouse. Each report covers the agent's architecture, filesystem access patterns, network behavior, and how Safehouse constrains it.

The access columns in each report (`R`, `R/W`) describe what the agent itself reads or writes, based on its source. They do not describe what Safehouse grants. For the enforced rules, see the agent's profile under [`profiles/60-agents/`](https://github.com/eugene1g/agent-safehouse/tree/main/profiles/60-agents).

| Agent | Description |
|-------|-------------|
| [Aider](./aider.md) | Python-based AI coding assistant (CLI) |
| [Auggie (Augment Code)](./auggie.md) | Augment Code's AI coding agent |
| [Claude Code](./claude-code.md) | Anthropic's proprietary AI coding agent (CLI/TUI) |
| [Cline](./cline.md) | VS Code extension AI coding assistant |
| [Codex](./codex.md) | OpenAI Codex CLI agent |
| [Copilot CLI](./copilot-cli.md) | GitHub's terminal-native AI coding agent |
| [Cursor Agent](./cursor-agent.md) | Cursor's built-in AI agent mode |
| [Droid (Factory CLI)](./droid.md) | Factory's autonomous coding agent |
| [Gemini CLI](./gemini-cli.md) | Google's Gemini-powered CLI agent |
| [Goose](./goose.md) | Block's open-source AI coding agent |
| [Kilo Code](./kilo-code.md) | VS Code extension AI coding assistant |
| [OpenCode](./opencode.md) | Open-source AI coding agent (CLI/TUI) |
| [Pi](./pi.md) | Pi coding agent |
