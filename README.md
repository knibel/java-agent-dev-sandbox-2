# Java Copilot Dev Sandbox

A Docker-based Java development environment with GitHub Copilot and Azure DevOps integration pre-configured.

## Tools included

| Tool | Version |
|------|---------|
| Java JDK | 25 (Eclipse Temurin) |
| Gradle | 8.12 |
| Maven | latest (from Ubuntu repos) |
| Eclipse JDT Language Server | 1.40.0 |
| Azure CLI | latest |
| Azure DevOps CLI extension | latest (`az extension add azure-devops`) |
| GitHub CLI | latest |
| GitHub Copilot CLI | latest (`gh extension install github/gh-copilot`) |
| Neovim | latest stable (with Java LSP + Copilot plugins) |

## Copilot integrations

- **GitHub Copilot + Java Language Server**: Neovim is configured with `nvim-jdtls` (Java LSP) and `copilot.vim`. Opening any `.java` file automatically starts the language server and activates inline Copilot suggestions.
- **GitHub Copilot + Azure DevOps (native agent skill)**: The Azure DevOps GitHub Copilot extension is a *native* Copilot skill (not MCP). It is enabled at GitHub organization/repository level via the GitHub Marketplace app. Inside the container, `az devops` is fully authenticated with your PAT so the Copilot agent can call back to Azure DevOps without further prompts. A convenience wrapper `copilot-azdo` is also provided.
- **Copilot CLI unrestricted**: `gh copilot` is configured with `allow-everything true`, permitting all file access and tool invocations without per-prompt confirmation.

> **Security note**: The `allow-everything` setting removes interactive confirmation for file reads and tool executions. This is appropriate for a sandboxed development container. Do not use this setting in environments where untrusted code or untrusted prompts may be executed.

## Prerequisites

- Docker Engine running on the host machine
- `libsecret-tools` (`secret-tool`) for secure PAT storage: `sudo apt-get install libsecret-tools`

## One-time installation

```bash
chmod +x install.sh
./install.sh
```

The installer will:
1. Build the Docker image `copilot-dev-image`
2. Prompt for your **GitHub PAT** (scopes: `copilot`, `read:user`) and store it in the Linux keychain
3. Prompt for your **Azure DevOps PAT** and store it in the Linux keychain
4. Install `~/.local/bin/copilot-dev` and add it to your `PATH`

## Usage

```bash
# From any project directory — opens an interactive shell in the container
copilot-dev

# Run a one-off command
copilot-dev -- gradle build

# Specify an Azure DevOps organisation
AZURE_DEVOPS_ORG="https://dev.azure.com/myorg" copilot-dev
```

Inside the container:

```bash
# Java development
java --version
gradle build
mvn test

# GitHub Copilot CLI
gh copilot suggest "create a Spring Boot REST controller"
gh copilot explain "$(cat MyClass.java)"

# Azure DevOps via Copilot (native agent skill helper)
copilot-azdo "list open pull requests in my repo"

# Azure DevOps CLI directly
az devops project list

# Open a Java file in Neovim (LSP + Copilot active automatically)
nvim src/main/java/App.java
```

## Credential storage

PATs are stored using `secret-tool` (libsecret) under the following attributes:

| Secret | Service | Token |
|--------|---------|-------|
| GitHub PAT | `github` | `pat` |
| Azure DevOps PAT | `azure-devops` | `pat` |

To update a PAT, re-run `install.sh` and choose to replace the existing secret, or use `secret-tool` directly:

```bash
secret-tool store --label="GitHub PAT" service github token pat
```

## File layout

```
.
├── Dockerfile          # Container image definition
├── entrypoint.sh       # Container startup — configures CLI tools from PATs
├── install.sh          # Host install — builds image, stores PATs, adds alias
├── start-dev.sh        # Host script — retrieves PATs and launches container
└── config/
    └── nvim/
        └── init.lua    # Neovim config (Java LSP + GitHub Copilot)
```