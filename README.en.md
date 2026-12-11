# CUMOB One-Click Installer: No login, no subscription, connect Codex, Claude, and Antigravity to the CUMOB API

[中文](README.md)

Both macOS and Windows support **Codex, Claude Code, Claude Desktop (media MCP), and Antigravity**. Antigravity connects directly to CUMOB's Gemini gateway without Google sign-in or CC Switch.

> Select one client or Install all. Install all skips undetected clients, asks for the Key once, and reports each result. Unattended defaults are unchanged: Bash selects detected Codex / Claude Code clients, and Windows defaults to Codex.

Depending on the selected client, the installer:

1. Installs the latest `cumob-media-generation` Skill
2. Writes the CUMOB provider configuration
3. Configures the authenticated CUMOB remote catalog at `/v1/codex/models`
4. Merges the CUMOB API Key into Codex `auth.json`
5. Configures the Antigravity gateway, chat model, and media Skill, or registers the Claude Desktop media MCP

## Goals

- **Codex:** Configure the CUMOB provider, model catalog, permission policy, and `auth.json`, then install the Skill.
- **Claude Code:** Configure CUMOB / OpenAI-compatible environment variables in `settings.json`, install the Skill, and create the `/cumob-media` command.
- **Claude Desktop:** Register the image and video MCP tools without changing chat or sign-in.
- **Antigravity:** Configure the Gemini gateway and default chat model, and install the media Skill. The app reads the CUMOB model catalog directly.
- Users only need a tiny install entry file and a double-click; the installer pulls the Skill and config template from GitHub and validates the catalog on CUMOB. The local installer copy can be deleted afterward.
- Real API keys are never packaged.
- Re-running the installer upgrades safely, backing up Codex files first and renaming an existing Claude Code Skill directory before replacement.

## Repositories

- Installer: [`66964432/cumob-oneclick-installer`](https://github.com/66964432/cumob-oneclick-installer)
- Skill: [`66964432/cumob-media-generation`](https://github.com/66964432/cumob-media-generation)
- Latest release: https://github.com/66964432/cumob-oneclick-installer/releases/latest

## Client Support

| Client | Automatically configured | Default directory |
| --- | --- | --- |
| OpenAI Codex | CUMOB provider, model catalog, `config.toml`, `auth.json`, and Skill | `~/.codex` |
| Claude Code | `settings.json` environment variables, Skill, and `/cumob-media` custom command | `~/.claude` |
| Claude Desktop | `cumob-media` MCP tools | macOS: `~/Library/Application Support/Claude/`; Windows: `%APPDATA%\Claude\` or app package config |
| Antigravity | CUMOB `genai` gateway, API key, default chat model, and media Skill | `~/.gemini/config/config.json` (Windows: `%USERPROFILE%\.gemini\config\config.json`) |

### Codex

The Codex install writes or updates:

- The CUMOB provider, default model, and model catalog in `config.toml`
- `OPENAI_API_KEY` in `auth.json`
- `skills/cumob-media-generation/` and its image / video scripts

### Claude Code

The Claude Code install:

- Merges or creates `settings.json`, preserving existing settings, and writes `CUMOB_API_KEY`, `CUMOB_BASE_URL`, `OPENAI_API_KEY`, and `OPENAI_BASE_URL`
- Installs `cumob-media-generation` into `skills/cumob-media-generation/`
- Creates `commands/cumob-media.md`, making `/cumob-media` available for quick image / video Skill usage
- macOS tries `claude plugin install` when available, falling back to a local copy; Windows PowerShell copies the Skill directly without Git Bash or WSL.

> The Claude Code API key is stored in the `settings.json` environment configuration. Protect this file like any other local secret.

### Claude Desktop

Quit Claude Desktop before installing. The installer reuses the existing MCP server from `cumob-media-generation` and needs Node.js 18+ and npm. It installs locked dependencies, verifies tool discovery, backs up the existing configuration, and merges only `mcpServers.cumob-media`. If several configs exist, choose the active one or set `CLAUDE_DESKTOP_CONFIG_PATH`. Restart Claude Desktop to use the tools; this does not change chat or sign-in.

### Antigravity

- Quit Antigravity before running the installer. macOS uses Python 3 for gateway setup; Windows uses PowerShell. The media Skill needs Node.js 18+, which the Windows installer can install when needed.
- Only `gateway.enabled`, `gateway.url`, `gateway.apiKey`, `gateway.wireProtocol`, and `models.defaultModelId` are updated. The gateway uses the CUMOB HTTPS origin without `/v1` and the `genai` wire protocol. Plugins, permissions, and other settings are preserved.
- Before writing, the installer checks `/v1beta/models` and `/v1beta/models/{model}` with your CUMOB Key. It keeps an available existing default, otherwise prefers `gemini-4-argon`, then the first usable model. A failed check leaves the file unchanged. An empty key prompt only reuses a key from the same CUMOB gateway.
- Replacing another gateway requires confirmation. Existing config is backed up alongside `config.json` as `config.cumob-backup-*.json`. Both can contain a plaintext key. To restore, quit Antigravity and replace `config.json` with the backup. Override the config path with `ANTIGRAVITY_CONFIG_PATH`.
- Restart Antigravity to load the catalog and the `cumob-media-generation` Skill. The Skill reuses the gateway URL and Key. This does not configure Antigravity IDE or install a local proxy.

## Prerequisites

1. The client you want to configure is installed: [Codex](https://chatgpt.com/codex), [Claude Code](https://docs.anthropic.com/en/docs/claude-code), Claude Desktop, or Antigravity
2. The machine can access GitHub
3. You have a CUMOB API Key ready (see “How to Get a CUMOB API Key” below)
4. Node.js 18+ or Python 3 is recommended for image / video generation; on Windows, the installer can install Node.js LTS when neither runtime is present

## How to Get a CUMOB API Key

This installer does not ship any API key. Create one yourself after signing in to the CUMOB platform at https://api.cumob.com.

### Platform and Domains

| Purpose | Domain |
| --- | --- |
| Platform entry (create keys, manage account) | [https://api.cumob.com](https://api.cumob.com) |
| API endpoint (International) | `https://api.cumob.com/v1` |
| API endpoint (Asia) | `https://api.cumob.cn/v1` |

Notes:

- For user access and key management, open: https://api.cumob.com
- The installer’s `base_url` should use the API endpoint: `https://api.cumob.com/v1` or `https://api.cumob.cn/v1`
- Platform access and Codex requests both use CUMOB domains; choose the `.com` / `.cn` route during install as needed

### Recommended steps

1. Open the [CUMOB API Key page](https://api.cumob.com/token)
2. Sign up, or log in with an existing account
3. Create / copy an API Key in the API Key page
4. Return to this installer and paste the key when prompted
5. If you need a different route, choose during install:
   - `1` → `https://api.cumob.com/v1` (default)
   - `2` → `https://api.cumob.cn/v1`

If the console labels differ slightly from the wording above, follow the UI on the platform. As long as you can create and copy an API Key, you are ready.

## One-Click Install (Recommended)

> Both launchers use the same menu: `1` Codex, `2` Claude Code, `3` Claude Desktop, `4` Antigravity, `5` Install all, or `Q` Quit.

### macOS

1. Download: [`install-macos.command`](https://github.com/66964432/cumob-oneclick-installer/releases/latest/download/install-macos.command)
2. Double-click to run
3. If macOS blocks the file:
   - Right-click the file → Open
   - Or allow it in System Settings → Privacy & Security
4. Choose a client and enter your CUMOB API Key when prompted
   - Input is hidden by design
   - Press Enter to keep an existing key
6. Close the window after you see `Installation finished`
7. Restart the selected client

### Windows

1. Download: [`install-windows.cmd`](https://github.com/66964432/cumob-oneclick-installer/releases/latest/download/install-windows.cmd)
2. Double-click to run
3. If SmartScreen blocks it, choose Run anyway
4. Choose a client or Install all
5. Enter your CUMOB API Key when prompted
   - Input is hidden by design
   - Press Enter to keep an existing key
6. Press any key to close the window after `Installation finished`
7. Restart the selected client

Parallels shared folders under `\\Mac\...` are supported. The launcher temporarily maps the UNC path to a drive letter for CMD compatibility.

Even if you only download the entry file, the installer still pulls from GitHub:

- Latest installer logic
- Latest config template
- Latest media Skill or Claude Desktop media MCP server

Fastest path:

**Download entry → Double-click → Choose client → Enter API Key → Restart client**

## Install From Source

macOS / Linux:

```bash
git clone https://github.com/66964432/cumob-oneclick-installer.git
cd cumob-oneclick-installer
bash install.sh
```

Windows PowerShell:

```powershell
git clone https://github.com/66964432/cumob-oneclick-installer.git
cd cumob-oneclick-installer
.\install.ps1
```

For unattended installation, securely provide `CUMOB_INSTALL_API_KEY` or keep a compatible key already configured in each client. Examples:

```bash
bash install.sh --target antigravity --no-prompt
bash install.sh --all --no-prompt
```

```powershell
.\install.ps1 -Target antigravity -NoPrompt
.\install.ps1 -Target all -NoPrompt
```

Add `--dry-run` / `-DryRun` to preview the config path without network or file writes. To explicitly replace a third-party gateway in unattended mode, add `--replace-antigravity-gateway` / `-ReplaceAntigravityGateway`.

## What Gets Written

Default install location:

- Prefer the `CODEX_HOME` environment variable
- On Windows image generation, also infer Codex home from the installed skill path
- Otherwise:
  - macOS: `~/.codex`
  - Windows: `%USERPROFILE%\.codex`
- If a restricted shell still cannot resolve it, pass an absolute `--codex-home`

Files written:

```text
<CODEX_HOME>/
├── auth.json
├── config.toml
├── skills/
│   └── cumob-media-generation/
└── backups/
    └── cumob-installer-YYYYMMDD-HHMMSS/

<CLAUDE_HOME>/
├── settings.json
├── skills/
│   └── cumob-media-generation/
└── commands/
    └── cumob-media.md
```

The installer configures, depending on the selected clients:

- The latest `cumob-media-generation` Skill
- The CUMOB model catalog and provider config (Codex)
- The CUMOB API Key (Codex in `auth.json`; Claude Code in `settings.json` environment variables)
- The `/cumob-media` command when Claude Code is selected

## Verify Success

Check the selected client:

**Codex**

1. CUMOB models appear in the model list, for example `gpt-5.6-sol`
2. The `cumob-media-generation` Skill is available
3. Image generation no longer complains about a missing API Key / provider

**Claude Code**

1. `~/.claude/settings.json` contains the CUMOB environment variables
2. `~/.claude/skills/cumob-media-generation/SKILL.md` exists
3. The `/cumob-media` command is available, or Claude Code can invoke the Skill directly

**Claude Desktop:** Restart and confirm that `cumob-media` provides the `generate_image` and `generate_video` tools.

**Antigravity:** Restart and check the CUMOB model catalog and `cumob-media-generation` Skill. The media launcher reads the standard `~/.gemini/config/config.json`; use `ANTIGRAVITY_CONFIG_PATH` to test the installer against a temporary config.

## Upgrade

When the Skill or config is updated later:

1. Double-click the same install entry again
2. The installer re-downloads the latest version and upgrades in place
3. Your other Codex settings are preserved
4. Old files are backed up automatically

## Config Strategy

The installer never fully overwrites `config.toml`. It will:

- Back up the old config, auth, model catalog, and Skill first
- Back up and remove the legacy `cumob-image-generation4codex` directory during upgrades to avoid duplicate Skills
- Remove the previous CUMOB provider section and installer-managed section
- Write `model_catalog_url` for the selected CUMOB domain, remove top-level `model_catalog_json`, and enable API-key model discovery
- Back up and retain any old local catalog without referencing it; reject conflicting CUMOB profile overrides before changes
- Preserve other providers / MCP / plugins / desktop settings / project permissions
- Merge Claude Code's `settings.json.env` without replacing unrelated environment variables
- Support re-runs without creating duplicate TOML keys

Managed defaults:

```toml
model_provider = "cumob"
model = "gpt-6-astra"
disable_response_storage = true
model_reasoning_effort = "high"

[model_providers.cumob]
name = "cumob"
wire_api = "responses"
image_api = "images"
image_model = "gpt-image-2.5"
video_api = "videos"
video_model = "minimax-h3-2k"
requires_openai_auth = true
base_url = "https://api.cumob.com/v1"
model_catalog_url = "https://api.cumob.com/v1/codex/models"

[features]
api_key_model_discovery = true
```

### Remote catalogs and migration

- Codex discovers models through `/v1/codex/models` on the selected CUMOB domain, using the provider's credentials. The installer never sends that key to GitHub and never follows catalog redirects.
- `payload/cumob-models.json` remains a server publishing reference, not a client installation dependency. The server deployment must actually publish updated entries; a GitHub commit alone does not update a running server.
- Before changing Codex config, authentication or Skill files, the installer validates the endpoint with the supplied API key or the existing `auth.json` `OPENAI_API_KEY`. The lowest-priority visible API-supported model supplies the initial model and reasoning level. Model names in examples are illustrative.
- Missing credentials, HTTP errors, timeouts, redirects, responses exceeding 1 MiB, invalid JSON, and catalogs without an eligible default abort installation without falling back to a packaged catalog.
- After installation, Codex handles discovery and caching. Restart Codex after publishing a catalog change to verify its list. No retained installer, startup wrapper or scheduled task is needed.
- Catalog refreshes do not rewrite the user's selected `model`, reasoning effort or existing sessions. If the server removes the selected model, choose an available model; rerunning the installer selects initial defaults again.
- Migration removes the top-level local catalog override because it prevents remote fetching. Conflicting CUMOB profile settings stop installation with an actionable message; profiles explicitly using another provider remain intact.
- Other `[features]` settings are preserved. Inline `features = {...}` and top-level dotted feature settings other than the discovery switch must first be converted to a `[features]` table to avoid corrupting TOML.
- Use an up-to-date Codex version supporting `model_catalog_url` and API-key discovery. No silent legacy local-catalog mode is installed. If the client version cannot be detected, the server must support a default catalog; optionally set `CUMOB_CODEX_CLIENT_VERSION=0.162.1` to your actual `major.minor.patch` version.
- `CUMOB_MODELS_URL` is retired. The catalog URL is derived from the selected CUMOB `base_url`; arbitrary credential-receiving catalog URLs are not supported.

Image and video models are provider settings and remain managed by `image_model` and `video_model` in `payload/cumob-config.template.toml`.

`base_url` accepts both `https://api.cumob.com/v1` and `https://api.cumob.cn/v1`.

- Interactive install prompt: `1 = https://api.cumob.com/v1` (default), `2 = https://api.cumob.cn/v1`
- No selection within 15 seconds automatically keeps the default `.com`
- `--no-prompt` / non-interactive installs use the default `.com`
- Force and skip the prompt with `CUMOB_BASE_URL=https://api.cumob.cn/v1`
- Image scripts always follow the Codex provider `base_url` and never hardcode one domain

## Security

- Release packages and the repository never include real API keys
- The API Key is not passed as a CLI argument and is not written to install logs
- For Codex, a new key is written only to `OPENAI_API_KEY` in `auth.json`
- For Claude Code, a new key is written to `CUMOB_API_KEY` and `OPENAI_API_KEY` in `settings.json`
- Existing unrelated auth / settings fields are preserved
- If no key is entered, existing authentication data is kept

Non-interactive install:

```bash
CUMOB_INSTALL_API_KEY="your-key" bash install.sh --no-prompt
```

```powershell
$env:CUMOB_INSTALL_API_KEY = "your-key"
.\install.ps1 -NoPrompt
Remove-Item Env:CUMOB_INSTALL_API_KEY
```

## Advanced Options

Dry run without modifying files:

```bash
bash install.sh --dry-run
```

```powershell
.\install.ps1 -DryRun
```

Custom Codex / Claude Code homes:

```bash
CODEX_HOME="/custom/codex" CLAUDE_HOME="/custom/claude" bash install.sh
```

```powershell
$env:CODEX_HOME = "D:\CodexHome"
$env:CLAUDE_HOME = "$env:USERPROFILE\.claude"
.\install.ps1
```

Preview platform detection and paths without modifying files:

```bash
bash install.sh --dry-run
```

Custom remote sources:

```bash
export CUMOB_INSTALLER_URL="https://github.com/66964432/cumob-oneclick-installer/archive/refs/heads/main.zip"
export CUMOB_SKILL_URL="https://github.com/66964432/cumob-media-generation/archive/refs/heads/main.zip"
bash install.sh
```

Windows image runtime controls:

```powershell
# Skip automatic Node.js install and keep only the PowerShell fallback
$env:CUMOB_SKIP_NODE_INSTALL = "1"
.\install.ps1 -NoPrompt

# Custom Node install directory / download source
$env:CUMOB_NODE_INSTALL_DIR = "$env:LOCALAPPDATA\my-cumob-node"
$env:CUMOB_NODE_DIST_URL = "https://nodejs.org/dist/v22.14.0/node-v22.14.0-win-x64.zip"
.\install.ps1 -NoPrompt
```

## FAQ

### 1. Install fails with a network error

Confirm that:

- GitHub is reachable
- No corporate proxy / firewall is blocking the download
- These repositories are accessible:
  - `https://github.com/66964432/cumob-oneclick-installer`
  - `https://github.com/66964432/cumob-media-generation`

Then run the installer again.

### 2. Install succeeded, but the client does not show the change

Try:

1. Fully quit Codex / Claude Code and reopen it
2. Or create a new task
3. In Codex, re-check the model list and Skill; in Claude Code, check the `/cumob-media` command and Skill

### 3. Where do I get an API Key?

Open the CUMOB platform: https://api.cumob.com  
Sign in, create / copy an API Key, then run the installer and paste it. See “How to Get a CUMOB API Key” above for details.

### 4. What if I entered the wrong API Key?

Run the install entry again and type the correct key.

### 5. Will this overwrite my existing Codex / Claude Code configuration?

No full overwrite. The installer only:

- Updates CUMOB-related settings
- Preserves other Codex providers / plugins / desktop settings
- Merges Claude Code's `settings.json.env`
- Backs up Codex files before replacement and renames an existing Claude Code Skill directory to `.bak.YYYYMMDD-HHMMSS`

Codex backup directories:

- macOS: `~/.codex/backups/`
- Windows: `%USERPROFILE%\.codex\backups\`

Claude Code Skill backup:

- `~/.claude/skills/cumob-media-generation.bak.YYYYMMDD-HHMMSS/`

## Requirements

- Codex and/or Claude Code installed
- Network access to GitHub
- macOS / Linux: Bash, curl, unzip, and Node.js 18+ or Python 3
- The Windows PowerShell entry supports all four clients and Install all
- The Claude Code CLI (`claude`) is optional; when available, the installer tries plugin installation first and falls back automatically
- The image Skill prefers Node.js 18+ or Python 3
- The Windows installer detects image runtimes automatically:
  - Reuses an existing Node.js 18+ or Python 3 installation
  - If neither is present, downloads Node.js LTS from nodejs.org into `%LOCALAPPDATA%\cumob-nodejs` and adds it to the current process PATH and the user PATH
  - Skip automatic install with `CUMOB_SKIP_NODE_INSTALL=1`
  - Optional overrides: `CUMOB_NODE_DIST_URL`, `CUMOB_NODE_INDEX_URL`, `CUMOB_NODE_INSTALL_DIR`
- Windows still keeps a PowerShell 5.1 fallback for emergency use when Node/Python are unavailable
- The image Skill on macOS / Linux still requires Node.js 18+ or Python 3

The Windows installation adds a unified launcher to the Skill:

```powershell
& "$env:USERPROFILE\.codex\skills\cumob-media-generation\scripts\generate-image-windows.cmd" `
  --prompt "A quick test image" `
  --out "$env:TEMP\cumob-test.png" `
  --dry-run
```

The launcher reads the Codex CUMOB configuration and `auth.json` automatically, prefers Node.js / Python, and only uses the built-in PowerShell fallback when needed.

## Development And Verification

macOS / Linux:

```bash
bash tests/test-install.sh
```

Catalog preflight and TOML merge tests (development / CI requires Python 3.11+):

```bash
python3 tests/test-remote-catalog.py
```

Windows:

```powershell
.\tests\test-install.ps1
```

Live network verification (downloads the Skill from GitHub):

```bash
CUMOB_LIVE_TEST=1 bash tests/test-install.sh
```

Build local release artifacts:

```bash
bash build-release.sh
```

## Repository Layout

```text
cumob-oneclick-installer/
├── install-macos.command
├── install-windows.cmd
├── install.sh
├── install.ps1
├── payload/
│   ├── cumob-config.template.toml
│   ├── cumob-models.json  # Server publishing reference; not installed
│   ├── generate-image.ps1
│   └── generate-image-windows.cmd
├── scripts/
├── tests/
├── .github/workflows/
├── README.md
├── README.en.md
└── SOURCE.json
```

Users run the installer entry point once. Installer logic and the Skill are published through GitHub; CUMOB serves the current model catalog directly.
