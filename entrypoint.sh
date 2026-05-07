#!/usr/bin/env bash
# ==============================================================================
# entrypoint.sh — Container startup configuration
#
# Environment variables consumed:
#   GITHUB_PAT          GitHub Personal Access Token (required for Copilot CLI)
#   AZURE_DEVOPS_PAT    Azure DevOps Personal Access Token
#   AZURE_DEVOPS_ORG    Azure DevOps organisation URL
#                       (e.g. https://dev.azure.com/myorg)
# ==============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# GitHub CLI authentication + Copilot CLI configuration
# ---------------------------------------------------------------------------
if [[ -n "${GITHUB_PAT:-}" ]]; then
    echo "==> Authenticating GitHub CLI …"
    echo "${GITHUB_PAT}" | gh auth login --with-token

    # Allow GitHub Copilot CLI to use all tools and access all files
    # (no interactive confirmation prompts)
    gh copilot config set allow-everything true 2>/dev/null || true

    # Authenticate Neovim Copilot plugin (token written to the expected path)
    COPILOT_TOKEN_DIR="${HOME}/.config/github-copilot"
    mkdir -p "${COPILOT_TOKEN_DIR}"
    if [[ ! -f "${COPILOT_TOKEN_DIR}/hosts.json" ]]; then
        printf '{"github.com":{"user":"copilot-dev","oauth_token":"%s"}}\n' \
            "${GITHUB_PAT}" > "${COPILOT_TOKEN_DIR}/hosts.json"
    fi

    echo "==> GitHub CLI authenticated."
else
    echo "WARNING: GITHUB_PAT is not set — GitHub Copilot CLI features will not be available."
fi

# ---------------------------------------------------------------------------
# Azure CLI + Azure DevOps authentication
# ---------------------------------------------------------------------------
if [[ -n "${AZURE_DEVOPS_PAT:-}" ]]; then
    echo "==> Authenticating Azure DevOps CLI …"
    # azure-devops extension reads AZURE_DEVOPS_EXT_PAT automatically, but we
    # also invoke 'az devops login' so interactive sessions work seamlessly.
    export AZURE_DEVOPS_EXT_PAT="${AZURE_DEVOPS_PAT}"
    if [[ -n "${AZURE_DEVOPS_ORG:-}" ]]; then
        printf '%s' "${AZURE_DEVOPS_PAT}" \
            | az devops login --organization "${AZURE_DEVOPS_ORG}" 2>/dev/null \
            || echo "WARNING: az devops login failed; PAT is still exported via AZURE_DEVOPS_EXT_PAT."
    else
        echo "INFO: AZURE_DEVOPS_ORG not set — skipping 'az devops login'."
        echo "      The PAT is still available via the AZURE_DEVOPS_EXT_PAT environment variable."
    fi
    echo "==> Azure DevOps CLI configured."
else
    echo "WARNING: AZURE_DEVOPS_PAT is not set — Azure DevOps features will not be available."
fi

# ---------------------------------------------------------------------------
# GitHub Copilot ↔ Azure DevOps native agent skill
#
# The Azure DevOps GitHub Copilot extension is a *native* Copilot agent skill
# (not MCP). It is enabled at GitHub organization level via the GitHub
# Marketplace app "GitHub Copilot for Azure DevOps".  Inside this container
# we ensure the az-cli is fully authenticated so that any Copilot prompt
# routed to the Azure DevOps skill can call back to 'az devops …' without
# further user interaction.
#
# We also write a small shell helper 'copilot-azdo' that prefixes prompts
# with the Azure DevOps context, making it convenient to use from the CLI.
# ---------------------------------------------------------------------------
cat > /usr/local/bin/copilot-azdo << 'SCRIPT'
#!/usr/bin/env bash
# Convenience wrapper: ask GitHub Copilot a question with Azure DevOps context.
# Usage: copilot-azdo "list my open pull requests"
ORG="${AZURE_DEVOPS_ORG:-unknown-org}"
PROMPT="[Azure DevOps context: org=${ORG}] $*"
exec gh copilot suggest --target shell "${PROMPT}"
SCRIPT
chmod +x /usr/local/bin/copilot-azdo

# ---------------------------------------------------------------------------
# Ensure workspace directory exists and is writable
# ---------------------------------------------------------------------------
mkdir -p /workspace

# ---------------------------------------------------------------------------
# Launch the requested command (default: interactive bash login shell)
# ---------------------------------------------------------------------------
exec "$@"
