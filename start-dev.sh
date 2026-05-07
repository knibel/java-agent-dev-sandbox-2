#!/usr/bin/env bash
# ==============================================================================
# start-dev.sh — Start the Copilot Java Dev Environment container
#
# PATs are read from the Linux secret store (libsecret / secret-tool).
# Set them with install.sh or manually:
#
#   secret-tool store --label="GitHub PAT" \
#       service github token pat
#
#   secret-tool store --label="Azure DevOps PAT" \
#       service azure-devops token pat
#
# Usage:
#   start-dev.sh [docker-run-extra-flags…]        # interactive shell
#   start-dev.sh -- bash -c "gradle build"        # one-shot command
# ==============================================================================
set -euo pipefail

IMAGE_NAME="${COPILOT_DEV_IMAGE:-copilot-dev-image}"
CONTAINER_NAME="copilot-dev-$$"

# ---------------------------------------------------------------------------
# Helper: pretty-print a step
# ---------------------------------------------------------------------------
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
# Retrieve PATs from the Linux secret store
# ---------------------------------------------------------------------------
step "Retrieving credentials from Linux keychain …"

GITHUB_PAT=""
AZURE_DEVOPS_PAT=""

if command -v secret-tool &>/dev/null; then
    GITHUB_PAT="$(secret-tool lookup service github token pat 2>/dev/null || true)"
    AZURE_DEVOPS_PAT="$(secret-tool lookup service azure-devops token pat 2>/dev/null || true)"
else
    echo "WARNING: 'secret-tool' not found; falling back to environment variables."
    echo "         Install libsecret-tools on the host for secure credential storage."
fi

# Allow override via environment variables (useful in CI)
GITHUB_PAT="${GITHUB_PAT:-${GITHUB_PAT_ENV:-}}"
AZURE_DEVOPS_PAT="${AZURE_DEVOPS_PAT:-${AZURE_DEVOPS_PAT_ENV:-}}"

if [[ -z "${GITHUB_PAT}" ]]; then
    echo "WARNING: GitHub PAT not found — GitHub Copilot features will be limited."
fi
if [[ -z "${AZURE_DEVOPS_PAT}" ]]; then
    echo "WARNING: Azure DevOps PAT not found — Azure DevOps features will be limited."
fi

# ---------------------------------------------------------------------------
# Ensure the image exists; build it if it does not
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! docker image inspect "${IMAGE_NAME}" &>/dev/null; then
    step "Image '${IMAGE_NAME}' not found — building from ${SCRIPT_DIR}/Dockerfile …"
    docker build -t "${IMAGE_NAME}" "${SCRIPT_DIR}"
fi

# ---------------------------------------------------------------------------
# Compose the docker run command
# ---------------------------------------------------------------------------
step "Starting container '${CONTAINER_NAME}' …"

# Mount the current working directory as /workspace so the developer can work
# on local projects.  Also mount ~/.ssh read-only for Git operations.
DOCKER_ARGS=(
    --rm
    --interactive
    --tty
    --name "${CONTAINER_NAME}"
    --hostname "copilot-dev"
    # Credentials (never written to the workspace mount; the GitHub Copilot
    # token is persisted in the internal 'copilot-dev-nvim-config' named volume)
    --env "GITHUB_PAT=${GITHUB_PAT}"
    --env "AZURE_DEVOPS_PAT=${AZURE_DEVOPS_PAT}"
    --env "AZURE_DEVOPS_ORG=${AZURE_DEVOPS_ORG:-}"
    # Mount current project and SSH keys
    --volume "$(pwd):/workspace"
    --volume "${HOME}/.ssh:/root/.ssh:ro"
    # Mount Git config for commit authoring
    --volume "${HOME}/.gitconfig:/root/.gitconfig:ro"
    # Persist Gradle and Maven caches across container runs
    --volume "copilot-dev-gradle-cache:/root/.gradle"
    --volume "copilot-dev-maven-cache:/root/.m2"
    # Persist Neovim plugin state / Copilot tokens
    --volume "copilot-dev-nvim-data:/root/.local/share/nvim"
    --volume "copilot-dev-nvim-config:/root/.config/github-copilot"
)

# Forward any extra flags the caller passed before '--'
EXTRA_ARGS=()
SEPARATOR_FOUND=false
for arg in "$@"; do
    if [[ "${arg}" == "--" ]]; then
        SEPARATOR_FOUND=true
    elif [[ "${SEPARATOR_FOUND}" == false ]]; then
        DOCKER_ARGS+=("${arg}")
    else
        EXTRA_ARGS+=("${arg}")
    fi
done

# Default command when none is provided
if [[ ${#EXTRA_ARGS[@]} -eq 0 ]]; then
    EXTRA_ARGS=("bash" "--login")
fi

exec docker run "${DOCKER_ARGS[@]}" "${IMAGE_NAME}" "${EXTRA_ARGS[@]}"
