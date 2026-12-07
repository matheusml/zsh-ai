# Install and configure zsh-ai

You'll need zsh 5.0+, `curl`, and `perl`. Install `jq` for more reliable response
parsing; the plugin also works without it.

## Install

Pick one method. Put your [provider settings](#providers) in `~/.zshrc` **before**
the plugin loads, and keep API keys out of public dotfiles.

### Homebrew

```zsh
brew install matheusml/zsh-ai/zsh-ai
```

Then add to `~/.zshrc`:

```zsh
source "$(brew --prefix)/share/zsh-ai/zsh-ai.plugin.zsh"
```

### Oh My Zsh

```zsh
git clone https://github.com/matheusml/zsh-ai "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-ai"
```

Add `zsh-ai` to your existing `plugins=(...)` list. Put provider settings above
the line that sources Oh My Zsh.

### Antigen

Add this after your provider settings and before `antigen apply`:

```zsh
antigen bundle matheusml/zsh-ai
```

### Manual

```zsh
git clone https://github.com/matheusml/zsh-ai ~/.zsh-ai
```

Then add `source ~/.zsh-ai/zsh-ai.plugin.zsh` to `~/.zshrc`.

## Providers

Anthropic is the default. Set its key, or choose another provider:

```zsh
export ZSH_AI_PROVIDER="openai"
export OPENAI_API_KEY="your-key-here"
```

| `ZSH_AI_PROVIDER` | API key variable | Default model |
| --- | --- | --- |
| `anthropic` | `ANTHROPIC_API_KEY` | `claude-haiku-4-5` |
| `openai` | `OPENAI_API_KEY` | `gpt-5.6-luna` |
| `gemini` | `GEMINI_API_KEY` | `gemini-3.5-flash-lite` |
| `mistral` | `MISTRAL_API_KEY` | `mistral-small-latest` |
| `grok` | `XAI_API_KEY` | `grok-4.3` |
| `qwen` | `QWEN_API_KEY` | `qwen3.8-flash` |
| `ollama` | None | `llama3.2` |
| `lmstudio` | None | `ornith-1.5-9b` |
| `apfel` | None | `apple-foundationmodel` |
| `t3` | None (uses T3 Code's Claude login) | `claude-haiku-5-5` via `claudeAgent` |

### Apfel

Apfel uses Apple's on-device model. It needs an Apple Silicon Mac, macOS 26 or
later, Apple Intelligence enabled, and the on-device model downloaded.

```zsh
brew install apfel
brew services start apfel
```

Then set this before the plugin loads:

```zsh
export ZSH_AI_PROVIDER="apfel"
```

Apfel has one fixed model: `apple-foundationmodel`. It does not use API keys.

`ZSH_AI_APFEL_URL` defaults to
`http://127.0.0.1:11434/v1/chat/completions`. Apfel and Ollama both use port
11434 by default. To run both, start Apfel on another local port and set its
full loopback endpoint:

```zsh
# In another terminal:
apfel --serve --port 11435

# In ~/.zshrc, before loading zsh-ai:
export ZSH_AI_PROVIDER="apfel"
export ZSH_AI_APFEL_URL="http://127.0.0.1:11435/v1/chat/completions"
```

zsh-ai does not use API keys or a hosted fallback for Apfel.

### T3 Code

The `t3` provider reuses the Claude Code CLI that T3 Code manages, with the
same login, so zsh-ai needs no API key. It reads T3's `settings.json` for the
provider instance's binary path and config directory, then runs `claude -p`
once with tools, MCP servers, slash commands, and session persistence disabled.
Nothing runs automatically and nothing shows up in T3 Code.

Sign Claude in from T3 Code's provider settings (or with `claude auth login`),
then set this before the plugin loads:

```zsh
export ZSH_AI_PROVIDER="t3"
```

| `ZSH_AI_T3_PROVIDER` | Runs | T3 settings used | Default model |
| --- | --- | --- | --- |
| `claudeAgent` (default), `claude`, `anthropic` | `claude -p` (tools & sessions off) | binary path, `CLAUDE_CONFIG_DIR` | `claude-haiku-5-5` |

Any other value is looked up as a T3 provider instance id, so a second Claude
account such as `claudeWork` with its own `CLAUDE_CONFIG_DIR` works too. Its
default model comes from its mapped `driver` in T3's `settings.json` (only the
`claudeAgent` driver is currently supported; unrecognized or unsupported
instances have no default model, so `zsh-ai` omits the `T3 model:` line unless
`ZSH_AI_T3_MODEL` is set).

Set `ZSH_AI_T3_MODEL` to pick a model. `ZSH_AI_T3_SETTINGS` overrides the
settings path, which defaults to `${T3CODE_HOME:-~/.t3}/userdata/settings.json`.
Without the file, zsh-ai uses `claude` from `PATH`.

### Ollama

With Ollama installed and running, download the model:

```zsh
ollama pull llama3.2
```

Set `export ZSH_AI_PROVIDER="ollama"` in `~/.zshrc`. No API key needed;
requests stay on your machine when you use the local server.

### LM Studio

Load the model you want to use in LM Studio, then start its local server
(Developer tab, port 1234). Set this in `~/.zshrc`:

```zsh
export ZSH_AI_PROVIDER="lmstudio"
```

No API key is needed. zsh-ai calls the OpenAI-compatible chat completions endpoint
(`/v1/chat/completions`) on `http://127.0.0.1:1234` and uses `ornith-1.5-9b` by default.
To use another loaded model or server:

```zsh
export ZSH_AI_LMSTUDIO_MODEL="qwen/qwen3.5-9b"
export ZSH_AI_LMSTUDIO_URL="http://127.0.0.1:1234/v1/chat/completions"  # full URL
```

Use the model identifier shown by LM Studio. `ZSH_AI_LMSTUDIO_MAX_TOKENS`
defaults to `256`.

### OpenAI-compatible endpoints

Point the OpenAI provider at a server that supports `/v1/chat/completions`:

```zsh
export ZSH_AI_PROVIDER="openai"
export ZSH_AI_OPENAI_URL="http://localhost:8080/v1/chat/completions"
export ZSH_AI_OPENAI_MODEL="your-model-name"
```

For a remote server, use HTTPS. If it requires authentication, set
`ZSH_AI_OPENAI_API_KEY`; it takes priority over `OPENAI_API_KEY`.

These optional settings are passed through to servers that support them:

| Variable | API field | Values |
| --- | --- | --- |
| `ZSH_AI_OPENAI_THINKING` | `chat_template_kwargs.enable_thinking` | `0` or `1` |
| `ZSH_AI_OPENAI_REASONING_EFFORT` | `reasoning_effort` | Depends on the server and model, e.g. `none` or `low` |

Leave them unset to use server defaults. The default OpenAI model and URL use
`reasoning_effort: none` unless overridden.

`ZSH_AI_OPENAI_MAX_TOKENS` defaults to `256` and must be a positive integer.
Increase it if a reasoning model runs out of tokens before producing a command.

### Custom provider

Set `ZSH_AI_PROVIDER="custom"` and define `_zsh_ai_query_custom` before the plugin
loads. It receives the request as `$1` and must print only the generated command
to stdout. On failure, return a nonzero status or print an `Error:` message.

Use `_zsh_ai_build_context` to collect shell context and
`_zsh_ai_get_system_prompt "$context"` to build the same prompt as the bundled
providers. The function can call your own CLI or API.

## Configuration

Put overrides before the plugin loads in `~/.zshrc`.

### Models and URLs

Use `ZSH_AI_<PROVIDER>_MODEL` to change a model:

```zsh
export ZSH_AI_OLLAMA_MODEL="llama3.2"
```

Use `ZSH_AI_<PROVIDER>_URL` to change an endpoint (built-in providers except Gemini).
Ollama expects a base URL, such as `http://localhost:11434`, with no `/v1` suffix.
The others expect the full API URL. See [lib/config.zsh](lib/config.zsh) for defaults.

### Prompt preferences

Add instructions without replacing the built-in command and quoting rules:

```zsh
export ZSH_AI_PROMPT_EXTEND="Prefer rg over grep, fd over find, and bat over cat."
```

### Inline trigger

The default trigger is `# `, including the space. To change it:

```zsh
export ZSH_AI_TRIGGER=",,"
```

To use only `zsh-ai "..."` and leave comments alone:

```zsh
export ZSH_AI_COMMENT_HOOK=false
```

`off`, `no`, `0`, and `disabled` also turn the hook off, ignoring case.

## Try it

Open a new terminal. Type `# show current date` and press Enter. A command like
`date` should appear, ready to review and run. If you changed the trigger, use your
new prefix; if you disabled the hook, use `zsh-ai "show current date"` instead.

If that fails, see [troubleshooting](TROUBLESHOOTING.md).
