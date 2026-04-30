FROM ubuntu:24.04

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Install system packages and dependencies
# Clean up apt cache in the same layer to reduce image size
RUN \
  apt-get update -y && \
  apt-get install -y --no-install-recommends \
  # Essential build tools
  build-essential \
  ca-certificates \
  # Version control
  git \
  git-lfs \
  # Shells and terminal
  zsh \
  tmux \
  # Modern CLI tools (available in Ubuntu repos)
  git-delta \
  ripgrep \
  bat \
  # Utilities
  curl \
  wget \
  sudo \
  unzip \
  zip \
  # SSL and security
  gnupg \
  openssh-client \
  # Text processing
  jq \
  # System utilities
  software-properties-common \
  apt-transport-https \
  lsb-release \
  # Process monitoring
  htop \
  # Directory tree
  tree \
  # Network tools
  netcat-openbsd \
  iputils-ping \
  # File utilities
  less \
  vim \
  && \
  add-apt-repository ppa:neovim-ppa/unstable -y && \
  apt-get update -y && \
  apt-get install -y --no-install-recommends neovim && \
  # Add Docker repository for Docker CLI
  install -m 0755 -d /etc/apt/keyrings && \
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc && \
  chmod a+r /etc/apt/keyrings/docker.asc && \
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null && \
  apt-get update -y && \
  apt-get install -y --no-install-recommends docker-ce-cli && \
  apt-get clean && \
  rm -rf /var/lib/apt/lists/*

ENV PATH="/root/.local/bin:${PATH}"

# Create user with sudo and no password
ARG USERNAME=dev
ARG USER_UID=1000
ARG USER_GID=$USER_UID

RUN \
  if ! getent group $USERNAME > /dev/null; then \
    if getent group $USER_GID > /dev/null; then \
      groupadd $USERNAME; \
    else \
      groupadd --gid $USER_GID $USERNAME; \
    fi; \
  fi && \
  if ! getent passwd $USERNAME > /dev/null; then \
    ACTUAL_GID=$(getent group $USERNAME | cut -d: -f3); \
    if getent passwd $USER_UID > /dev/null; then \
      useradd --gid $ACTUAL_GID -m -s /bin/zsh $USERNAME; \
    else \
      useradd --uid $USER_UID --gid $ACTUAL_GID -m -s /bin/zsh $USERNAME; \
    fi; \
  fi && \
  usermod -aG sudo $USERNAME && \
  echo "$USERNAME ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/$USERNAME && \
  chmod 0440 /etc/sudoers.d/$USERNAME

ENV PATH="/home/$USERNAME/.local/bin:${PATH}"

USER $USERNAME
WORKDIR /home/$USERNAME

# Switch to zsh for user-level installs
SHELL ["/bin/zsh", "-c"]

# Create shell config files and install shell tools in one layer for better caching
RUN \
  touch /home/$USERNAME/.bashrc /home/$USERNAME/.zshrc && \
  mkdir -p /home/$USERNAME/.local/bin

# Install mise (version manager)
RUN \
  curl https://mise.run | sh && \
  echo 'eval "$(~/.local/bin/mise activate bash)"' >> /home/$USERNAME/.bashrc && \
  echo 'eval "$(~/.local/bin/mise activate zsh)"' >> /home/$USERNAME/.zshrc

# Install starship prompt
RUN \
  curl -sS https://starship.rs/install.sh | sh -s -- --yes --bin-dir /home/$USERNAME/.local/bin && \
  echo 'eval "$(starship init bash)"' >> /home/$USERNAME/.bashrc && \
  echo 'eval "$(starship init zsh)"' >> /home/$USERNAME/.zshrc

# Install atuin (shell history)
RUN \
  curl --proto '=https' --tlsv1.2 -LsSf https://setup.atuin.sh | sh && \
  echo 'eval "$(atuin init bash)"' >> /home/$USERNAME/.bashrc && \
  echo 'eval "$(atuin init zsh)"' >> /home/$USERNAME/.zshrc

# Install direnv
RUN \
  curl -sfL https://direnv.net/install.sh | bash && \
  echo 'eval "$(direnv hook bash)"' >> /home/$USERNAME/.bashrc && \
  echo 'eval "$(direnv hook zsh)"' >> /home/$USERNAME/.zshrc

# Install zoxide (smarter cd)
RUN \
  curl -sS https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh | bash && \
  echo 'eval "$(zoxide init bash)"' >> /home/$USERNAME/.bashrc && \
  echo 'eval "$(zoxide init zsh)"' >> /home/$USERNAME/.zshrc

# Install fzf (fuzzy finder - required by git aliases)
RUN \
  git clone --depth 1 https://github.com/junegunn/fzf.git /home/$USERNAME/.fzf && \
  /home/$USERNAME/.fzf/install --all --no-bash --no-fish && \
  echo '[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh' >> /home/$USERNAME/.zshrc

# Install mise-managed tools
RUN \
  mise use node@24 && \
  mise use go && \
  mise use python && \
  mise use uv

# Install cursor-cli (ensure it's in PATH)
RUN \
  curl https://cursor.com/install -fsS | bash || true && \
  # cursor-cli installs to ~/.cursor/bin, add to PATH
  echo 'export PATH="$HOME/.cursor/bin:$PATH"' >> /home/$USERNAME/.zshrc && \
  echo 'export PATH="$HOME/.cursor/bin:$PATH"' >> /home/$USERNAME/.bashrc

# Install opencode (ensure it's in PATH)
RUN \
  env SHELL=/bin/bash curl -fsSL https://opencode.ai/install | bash || true && \
  # opencode installs to ~/.opencode/bin, add to PATH
  echo 'export PATH="$HOME/.opencode/bin:$PATH"' >> /home/$USERNAME/.zshrc && \
  echo 'export PATH="$HOME/.opencode/bin:$PATH"' >> /home/$USERNAME/.bashrc

# Configure opencode
RUN \
  git clone --depth 1 https://code.olsen.cloud/envs/home-manager /tmp/home-manager && \
  mkdir -p /home/$USERNAME/.config/opencode && \
  cp -r /tmp/home-manager/home/opencode/. /home/$USERNAME/.config/opencode/ && \
  rm -rf /tmp/home-manager

# Install kubectl
RUN \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) KUBECTL_ARCH="amd64" ;; \
    aarch64|arm64) KUBECTL_ARCH="arm64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  KUBECTL_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt) && \
  curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${KUBECTL_ARCH}/kubectl" && \
  chmod +x kubectl && \
  mv kubectl /home/$USERNAME/.local/bin/kubectl

# Install Helm (ensure it's in PATH)
RUN \
  curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash && \
  # Helm installs to ~/.local/bin which is already in PATH, but ensure it's there
  helm version || true

# Install Helm diff plugin
RUN \
  /home/$USERNAME/.local/bin/helm plugin install https://github.com/databus23/helm-diff || true

# Install AWS CLI
RUN \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) ARCH_TYPE="x86_64" ;; \
    aarch64|arm64) ARCH_TYPE="aarch64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  curl "https://awscli.amazonaws.com/awscli-exe-linux-${ARCH_TYPE}.zip" -o "awscliv2.zip" && \
  unzip -q awscliv2.zip && \
  ./aws/install --bin-dir /home/$USERNAME/.local/bin --install-dir /home/$USERNAME/.local/aws-cli && \
  rm -rf aws awscliv2.zip

# Install Terraform
RUN \
  TERRAFORM_VERSION=$(curl -s "https://api.github.com/repos/hashicorp/terraform/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' | sed 's/^v//') && \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) TERRAFORM_ARCH="amd64" ;; \
    aarch64|arm64) TERRAFORM_ARCH="arm64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  curl -L "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TERRAFORM_ARCH}.zip" -o terraform.zip && \
  unzip -q terraform.zip && \
  mv terraform /home/$USERNAME/.local/bin/terraform && \
  rm -f terraform.zip && \
  chmod +x /home/$USERNAME/.local/bin/terraform

# Install yazi (file manager - required by tmux config)
RUN \
  YAZI_VERSION=$(curl -s "https://api.github.com/repos/sxyazi/yazi/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/') && \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) YAZI_ARCH="x86_64" ;; \
    aarch64|arm64) YAZI_ARCH="aarch64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  curl -L "https://github.com/sxyazi/yazi/releases/download/${YAZI_VERSION}/yazi-${YAZI_VERSION}-${ARCH}-unknown-linux-gnu.tar.xz" -o yazi.tar.xz && \
  tar -xJf yazi.tar.xz && \
  mv yazi-*/yazi /home/$USERNAME/.local/bin/yazi && \
  rm -rf yazi-* yazi.tar.xz || \
  # Fallback: try installing via cargo if direct download fails
  (mise use cargo && cargo install --locked yazi-fm yazi-cli || true)

# Install GitHub CLI (gh)
RUN \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) GH_ARCH="amd64" ;; \
    aarch64|arm64) GH_ARCH="arm64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  GH_VERSION=$(curl -s "https://api.github.com/repos/cli/cli/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' | sed 's/^v//') && \
  curl -L "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${GH_ARCH}.tar.gz" -o gh.tar.gz && \
  tar -xzf gh.tar.gz && \
  mv gh_*/bin/gh /home/$USERNAME/.local/bin/gh && \
  rm -rf gh_* gh.tar.gz

# Install yq (YAML processor)
RUN \
  YQ_VERSION=$(curl -s "https://api.github.com/repos/mikefarah/yq/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/') && \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) YQ_ARCH="amd64" ;; \
    aarch64|arm64) YQ_ARCH="arm64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  curl -L "https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}/yq_linux_${YQ_ARCH}" -o /home/$USERNAME/.local/bin/yq && \
  chmod +x /home/$USERNAME/.local/bin/yq

# Install fd (modern find alternative)
RUN \
  FD_VERSION=$(curl -s "https://api.github.com/repos/sharkdp/fd/releases/latest" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/') && \
  ARCH=$(uname -m) && \
  case "$ARCH" in \
    x86_64) FD_ARCH="x86_64" ;; \
    aarch64|arm64) FD_ARCH="aarch64" ;; \
    *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
  esac && \
  curl -L "https://github.com/sharkdp/fd/releases/download/${FD_VERSION}/fd-${FD_VERSION}-${ARCH}-unknown-linux-gnu.tar.gz" -o fd.tar.gz && \
  tar -xzf fd.tar.gz && \
  mv fd-*/fd /home/$USERNAME/.local/bin/fd && \
  rm -rf fd-* fd.tar.gz

# Install tmux plugin manager (TPM) and configure tmux
RUN \
  mkdir -p /home/$USERNAME/.tmux/plugins && \
  git clone --depth 1 https://github.com/tmux-plugins/tpm /home/$USERNAME/.tmux/plugins/tpm && \
  mkdir -p /home/$USERNAME/.config/tmux

# Copy tmux config
COPY --chown=$USERNAME:$USERNAME ./configs/tmux.conf /home/$USERNAME/.config/tmux/tmux.conf

# Create symlink to ~/.tmux.conf for tmux to find it
RUN ln -sf /home/$USERNAME/.config/tmux/tmux.conf /home/$USERNAME/.tmux.conf

# Copy git config
COPY --chown=$USERNAME:$USERNAME ./configs/git.conf /home/$USERNAME/.gitconfig

# Install tmux plugins (TPM will install plugins defined in tmux.conf)
RUN /home/$USERNAME/.tmux/plugins/tpm/bin/install_plugins || true

# Configure nvim
RUN \
  nvim --version && \
  git clone --depth 1 https://code.olsen.cloud/envs/nvim /home/$USERNAME/.config/nvim && \
  nvim --headless '+Lazy install' +MasonInstallAll +qall || true

# Set default shell to zsh
SHELL ["/bin/zsh", "-c"]
