# shellcheck shell=bash
# Heavy user directories that both migration scripts move behind symlinks.
# Sourced, never executed. Add a new heavy tool here and re-run either script.

# Relative to the user's home.
readonly OFFLOAD_USER_DIRS=(
    .gradle        # Java/Gradle
    .npm           # npm cache
    .cargo         # Rust toolchain + cache
    .rustup        # Rust toolchains
    .nvm           # Node versions
    .jdks          # JetBrains JDKs
    .javacpp       # JavaCPP cache
    .android       # Android SDK/avd
    .vscode        # VSCode extensions
    .vscode-server # VSCode remote
    .codex         # Codex
    .net           # .NET
    .dotnet        # .NET SDK
    .pipx          # pipx
    .deno          # Deno
    .bun           # Bun runtime
    .yarn          # Yarn
    .pnpm-store    # pnpm content-addressable store
    .ollama        # Ollama models (huge)
    .lmstudio      # LM Studio
    .pyenv         # pyenv
    .rbenv         # rbenv
    .sdkman        # SDKMAN
    .conda         # Anaconda
    .miniconda3    # Miniconda
    .vagrant.d     # Vagrant
)

# Relative to ~/.local/share.
readonly OFFLOAD_SHARE_DIRS=(
    pnpm
    JetBrains
    pipx
    Steam
    flatpak
    containers
)
