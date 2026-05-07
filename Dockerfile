# ==============================================================================
# Java Copilot Dev Sandbox
# Tools pre-installed:
#   - Java JDK 25 (Eclipse Temurin)
#   - Gradle (latest stable)
#   - Maven
#   - Eclipse JDT Language Server
#   - Azure CLI + Azure DevOps extension
#   - GitHub CLI + GitHub Copilot CLI extension
#   - Neovim configured with Java LSP + GitHub Copilot integration
# ==============================================================================
FROM ubuntu:24.04

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC

# ---------------------------------------------------------------------------
# Base utilities
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        curl \
        wget \
        git \
        unzip \
        zip \
        gnupg2 \
        software-properties-common \
        ca-certificates \
        apt-transport-https \
        lsb-release \
        libsecret-tools \
        build-essential \
        bash-completion \
        less \
        vim-tiny \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# Java JDK 25 — Eclipse Temurin
# ---------------------------------------------------------------------------
RUN wget -qO - https://packages.adoptium.net/artifactory/api/gpg/key/public \
        | gpg --dearmor -o /usr/share/keyrings/adoptium.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] \
        https://packages.adoptium.net/artifactory/deb \
        $(. /etc/os-release && echo "$VERSION_CODENAME") main" \
        > /etc/apt/sources.list.d/adoptium.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends temurin-25-jdk \
    && rm -rf /var/lib/apt/lists/*

ENV JAVA_HOME=/usr/lib/jvm/temurin-25-amd64
ENV PATH="${JAVA_HOME}/bin:${PATH}"

# ---------------------------------------------------------------------------
# Maven (from Ubuntu repos — sufficient for most projects)
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends maven \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# Gradle (latest stable release)
# ---------------------------------------------------------------------------
ENV GRADLE_VERSION=8.12
RUN wget -q "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip" \
        -O /tmp/gradle.zip \
    && unzip -q /tmp/gradle.zip -d /opt \
    && ln -s "/opt/gradle-${GRADLE_VERSION}/bin/gradle" /usr/local/bin/gradle \
    && rm /tmp/gradle.zip

# ---------------------------------------------------------------------------
# Eclipse JDT Language Server (jdtls)
# ---------------------------------------------------------------------------
# The launcher JAR is placed at /opt/jdtls; a thin wrapper script at
# /usr/local/bin/jdtls makes it easy to start from editors.
ENV JDTLS_VERSION=1.40.0
# Discover the actual timestamped filename by scraping the milestones index page,
# then fall back to the rolling snapshot if the specific version is not yet available.
RUN mkdir -p /opt/jdtls \
    && JDTLS_FILENAME="$(curl -sf \
        "https://download.eclipse.org/jdtls/milestones/${JDTLS_VERSION}/" \
        | grep -oE "jdt-language-server-${JDTLS_VERSION}-[0-9]+\.tar\.gz" \
        | head -1)" \
    && if [ -n "${JDTLS_FILENAME}" ]; then \
        wget -q \
            "https://download.eclipse.org/jdtls/milestones/${JDTLS_VERSION}/${JDTLS_FILENAME}" \
            -O /tmp/jdtls.tar.gz; \
    else \
        echo "WARNING: Could not find JDTLS ${JDTLS_VERSION} milestone, using latest snapshot" >&2; \
        wget -q \
            "https://download.eclipse.org/jdtls/snapshots/jdt-language-server-latest.tar.gz" \
            -O /tmp/jdtls.tar.gz; \
    fi \
    && tar -xzf /tmp/jdtls.tar.gz -C /opt/jdtls \
    && rm /tmp/jdtls.tar.gz

# Convenience wrapper script for jdtls
RUN printf '#!/bin/bash\nexec java \\\n  -Declipse.application=org.eclipse.jdt.ls.core.id1 \\\n  -Dosgi.bundles.defaultStartLevel=4 \\\n  -Declipse.product=org.eclipse.jdt.ls.core.product \\\n  -Dlog.protocol=true \\\n  -Dlog.level=ALL \\\n  -Xmx1g \\\n  --add-modules=ALL-SYSTEM \\\n  --add-opens java.base/java.util=ALL-UNNAMED \\\n  --add-opens java.base/java.lang=ALL-UNNAMED \\\n  -jar "$(ls /opt/jdtls/plugins/org.eclipse.equinox.launcher_*.jar)" \\\n  -configuration /opt/jdtls/config_linux \\\n  -data "${1:-${HOME}/jdtls-workspace}" \\\n  "$@"\n' > /usr/local/bin/jdtls \
    && chmod +x /usr/local/bin/jdtls

# ---------------------------------------------------------------------------
# Azure CLI + Azure DevOps extension
# ---------------------------------------------------------------------------
RUN curl -sL https://aka.ms/InstallAzureCLIDeb | bash \
    && az extension add --name azure-devops --yes \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# GitHub CLI
# ---------------------------------------------------------------------------
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) \
        signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] \
        https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update \
    && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# GitHub Copilot CLI extension
# The extension is installed into /root/.local so it is available on startup.
# Authentication happens in entrypoint.sh using the supplied GITHUB_PAT.
# ---------------------------------------------------------------------------
# Pre-install the extension binary so it is available without network access
# at container start; auth is handled in the entrypoint.
RUN GITHUB_TOKEN=placeholder_will_be_replaced_at_runtime \
        gh extension install github/gh-copilot --force 2>/dev/null || true

# ---------------------------------------------------------------------------
# Neovim (latest stable AppImage — richer plugin support than apt version)
# ---------------------------------------------------------------------------
RUN wget -q "https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz" \
        -O /tmp/nvim.tar.gz \
    && tar -xzf /tmp/nvim.tar.gz -C /opt \
    && ln -s /opt/nvim-linux-x86_64/bin/nvim /usr/local/bin/nvim \
    && rm /tmp/nvim.tar.gz

# ---------------------------------------------------------------------------
# Neovim plugin bootstrap (lazy.nvim + plugins are pre-cloned here so the
# editor works offline; Copilot auth is handled in entrypoint.sh)
# ---------------------------------------------------------------------------
ENV NVIM_DATA=/root/.local/share/nvim

# lazy.nvim plugin manager
RUN git clone --filter=blob:none --branch=stable \
        https://github.com/folke/lazy.nvim.git \
        "${NVIM_DATA}/lazy/lazy.nvim"

# Plugins cloned directly so first launch is fully offline-capable
RUN git clone --filter=blob:none --depth=1 \
        https://github.com/github/copilot.vim.git \
        "${NVIM_DATA}/lazy/copilot.vim" \
    && git clone --filter=blob:none --depth=1 \
        https://github.com/mfussenegger/nvim-jdtls.git \
        "${NVIM_DATA}/lazy/nvim-jdtls" \
    && git clone --filter=blob:none --depth=1 \
        https://github.com/neovim/nvim-lspconfig.git \
        "${NVIM_DATA}/lazy/nvim-lspconfig"

# Copy Neovim configuration
COPY config/nvim/ /root/.config/nvim/

# ---------------------------------------------------------------------------
# Copy container entrypoint
# ---------------------------------------------------------------------------
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# ---------------------------------------------------------------------------
# Shell profile tweaks: PATH, useful aliases, tool completions
# ---------------------------------------------------------------------------
RUN printf '\n# --- copilot-dev environment ---\n\
export PATH="/usr/local/bin:${PATH}"\n\
# GitHub Copilot CLI: permit all file access and tool invocations\n\
export GH_COPILOT_ALLOW_DOTFILES=1\n\
# Azure DevOps CLI auto-detect PAT from env\n\
export AZURE_DEVOPS_EXT_PAT="${AZURE_DEVOPS_PAT:-}"\n\
# Gradle / Maven convenience aliases\n\
alias gw="./gradlew"\n\
alias mvnw="./mvnw"\n\
' >> /root/.bashrc

WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash", "--login"]
