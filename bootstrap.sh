#!/usr/bin/env bash

######################################################################
#        ______          __     ____                 __  ______      #
#       / ____/___  ____/ /__  / __ \____  _____    / / / / __ \     #
#      / /   / __ \/ __  / _ \/ / / / __ \/ ___/   / /_/ / / / /     #
#     / /___/ /_/ / /_/ /  __/ /_/ / /_/ (__  )   / __  / /_/ /      #
#     \____/\____/\__,_/\___/\____/ .___/____/   /_/ /_/\___\_\      #
#                                /_/                                 #
######################################################################

# CodeOps HQ dotfiles: one command, a full developer environment (macOS, Fedora and Ubuntu).
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/Ye-Myint-Oo/dotfiles/main/bootstrap.sh)
#
# What it does, in order:
#   1. moves every config it's about to replace to   ~/.dotfiles-backup/<date>/
#   2. installs the tools with dnf (Fedora), apt (Ubuntu) or, on macOS, straight from
#      GitHub releases into ~/.local — no Homebrew required (brew is just an optional extra)
#   3. clones this repo to ~/dotfiles (or updates it) and links the configs into place
#   4. asks which prompt you want: Powerlevel10k, Starship or Oh My Posh (all three look the same)
#   5. asks for your Git name and email (they're never stored in this repo)
#   6. installs the tmux and zsh plugins, makes zsh your shell
# Safe to run again: it skips what's already done.
#
# Options: --prompt powerlevel10k|starship|oh-my-posh   --name "Your Name"   --email you@example.com
#          --yes (no questions, use defaults)   --no-gui (skip Ghostty and the Nerd Font)
set -euo pipefail
USER=${USER:-$(id -un)}
# a stalled download (bad Wi-Fi, a slow mirror) gives up after 30 s instead of hanging forever
export GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=30

REPO_URL="${DOTFILES_REPO:-https://github.com/Ye-Myint-Oo/dotfiles.git}"
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y-%m-%d_%H%M%S)"
BINDIR="$HOME/.local/bin"
OPT_ROOT="$HOME/.local/opt"

# The dev-environment configs this script manages (paths relative to $HOME and to the repo).
# The desktop configs in the repo (sway, waybar, rofi…) are not touched.
LINKS=(
  .zshrc
  .p10k.zsh
  .config/zsh
  .config/starship
  .config/oh-my-posh
  .config/nvim
  .config/tmux/tmux.conf
  .config/ghostty
  .config/kitty
  .config/lazygit
  .config/yazi
)

usage() {
  cat <<'EOF'
CodeOps HQ dotfiles: one command, a full developer environment (macOS, Fedora and Ubuntu).

  bash <(curl -fsSL https://raw.githubusercontent.com/Ye-Myint-Oo/dotfiles/main/bootstrap.sh)

  --prompt powerlevel10k|starship|oh-my-posh   choose the zsh prompt (default powerlevel10k)
  --name "Your Name"                          Git author name
  --email you@example.com                     Git author email
  --yes                                       accept all defaults, ask nothing
  --no-gui                                    skip Ghostty and the JetBrains Mono Nerd Font
EOF
}

PROMPT_CHOICE="" GIT_NAME="" GIT_EMAIL="" ASSUME_YES=0 GUI=auto
while (($#)); do
  case $1 in
    --prompt) PROMPT_CHOICE=$2; shift ;;
    --name)   GIT_NAME=$2; shift ;;
    --email)  GIT_EMAIL=$2; shift ;;
    --yes|-y) ASSUME_YES=1 ;;
    --no-gui) GUI=0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

# ---------------------------------------------------------------- helpers
bold=$'\e[1m' green=$'\e[32m' yellow=$'\e[33m' red=$'\e[31m' reset=$'\e[0m'
step() { printf '\n%s==>%s %s%s%s\n' "$green" "$reset" "$bold" "$*" "$reset"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    %s!%s %s\n' "$yellow" "$reset" "$*"; }
die()  { printf '%sx%s %s\n' "$red" "$reset" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
quiet() {  # run a command silently; show its output only if it fails
  local log; log=$(mktemp)
  if "$@" >"$log" 2>&1; then rm -f "$log"; else local rc=$?; cat "$log" >&2; rm -f "$log"; return $rc; fi
}

# run a command with a timeout, without assuming GNU coreutils is present
timeout_run() {  # timeout_run <seconds> cmd [args…]
  local sec=$1; shift
  if have timeout; then timeout "$sec" "$@"
  elif have gtimeout; then gtimeout "$sec" "$@"
  elif have perl; then perl -e 'alarm shift; exec @ARGV' "$sec" "$@"
  else "$@"; fi
}

# Questions read from the terminal, so this also works through `bash <(curl …)`.
ask() {  # ask "Question" default -> REPLY
  local q=$1 def=${2-}
  if ((ASSUME_YES)) || [[ ! -r /dev/tty ]]; then REPLY=$def; return; fi
  read -r -p "    $q${def:+ [$def]}: " REPLY </dev/tty || true
  REPLY=${REPLY:-$def}
}

# ---------------------------------------------------------------- platform
OS=$(uname -s)
if [[ $OS == Darwin ]]; then
  DISTRO=macos
  MAC_ARCH=$(uname -m)  # arm64 or x86_64
  OS_LABEL="macOS $(sw_vers -productVersion 2>/dev/null || echo '') ($MAC_ARCH)"
  case $MAC_ARCH in
    arm64)  RUST_TRIPLE=aarch64-apple-darwin; AMD_ARCH=arm64 ;;
    x86_64) RUST_TRIPLE=x86_64-apple-darwin; AMD_ARCH=amd64 ;;
    *) die "unsupported architecture: $MAC_ARCH" ;;
  esac
else
  [[ -r /etc/os-release ]] || die "can't detect the distro (/etc/os-release missing)"
  . /etc/os-release
  case " ${ID:-} ${ID_LIKE:-} " in
    *" fedora "*) DISTRO=fedora ;;
    *" ubuntu "*|*" debian "*) DISTRO=ubuntu ;;
    *) die "only macOS, Fedora and Ubuntu are supported (found: ${PRETTY_NAME:-unknown})" ;;
  esac
  OS_LABEL="${NAME:-$DISTRO}${VERSION_ID:+ $VERSION_ID}"
fi

if ((EUID == 0)); then SUDO=""; else
  if have sudo; then SUDO="sudo"
  elif [[ $DISTRO != macos ]]; then die "sudo is needed to install packages"
  fi
fi

if [[ $GUI == auto ]]; then
  if [[ $DISTRO == macos ]]; then GUI=1
  elif [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]]; then GUI=1
  else GUI=0; fi
fi

printf '%sCodeOps HQ dotfiles%s · %s\n' "$bold" "$reset" "$OS_LABEL"

# ---------------------------------------------------------------- helpers (macOS installers)
# resolve the latest release tag for a GitHub repo without hitting the API (which is rate-limited)
gh_latest() {
  curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" \
    | sed 's#.*/##; s/#.*//'
}

# download a release archive and copy the named binaries into ~/.local/bin
fetch_bin() {  # fetch_bin <url> <binary> [<binary> …]
  local url=$1; shift
  local tmp arc f bin
  tmp=$(mktemp -d); arc="$tmp/archive"
  curl -fsSL -o "$arc" "$url" || { rm -rf "$tmp"; warn "download failed: $url"; return 1; }
  mkdir -p "$tmp/out"
  if [[ ${url##*.} == zip ]]; then
    quiet unzip -q -o "$arc" -d "$tmp/out" || { rm -rf "$tmp"; warn "unzip failed: $url"; return 1; }
  else
    quiet tar -xzf "$arc" -C "$tmp/out" || { rm -rf "$tmp"; warn "extract failed: $url"; return 1; }
  fi
  for bin in "$@"; do
    f=$(find "$tmp/out" -type f -name "$bin" -print -quit)
    if [[ -n $f ]]; then
      cp -f "$f" "$BINDIR/$bin" && chmod +x "$BINDIR/$bin" && info "$bin"
    else
      warn "couldn't find $bin in $url"
    fi
  done
  rm -rf "$tmp"
}

# tmux has no official macOS binary, so build it (and libevent) from source with the system compiler.
# Its dependencies stay in ~/.local/opt/tmux-deps so ~/.local/bin stays clean; only tmux is linked.
build_tmux() {
  local deps="$OPT_ROOT/tmux-deps" tmuxp="$OPT_ROOT/tmux" tmp rc
  tmp=$(mktemp -d)
  (
    set -e
    mkdir -p "$deps" "$tmuxp"
    cd "$tmp"
    curl -fsSL -o libevent.tgz "https://github.com/libevent/libevent/releases/download/release-2.1.12-stable/libevent-2.1.12-stable.tar.gz"
    tar -xzf libevent.tgz
    cd libevent-2.1.12-stable
    ./configure --prefix="$deps" --disable-openssl --disable-samples --disable-libevent-regress >/dev/null
    make -j4 >/dev/null 2>&1
    make install >/dev/null
    cd "$tmp"
    curl -fsSL -o tmux.tgz "https://github.com/tmux/tmux/releases/download/3.8a/tmux-3.8a.tar.gz"
    tar -xzf tmux.tgz
    cd tmux-3.8a
    ./configure --prefix="$tmuxp" --disable-utf8proc --disable-jemalloc \
      CPPFLAGS="-I$deps/include" CFLAGS="-I$deps/include" LDFLAGS="-L$deps/lib" >/dev/null
    make -j4 >/dev/null 2>&1
    make install >/dev/null
  )
  rc=$?
  rm -rf "$tmp"
  [[ $rc -eq 0 ]] && ln -sfn "$tmuxp/bin/tmux" "$BINDIR/tmux"
  return $rc
}

# ---------------------------------------------------------------- 1. backup
step "Backing up your current configs"
backed_up=0
for rel in "${LINKS[@]}"; do
  target="$HOME/$rel"
  [[ -e $target || -L $target ]] || continue
  # already linked to these dotfiles? nothing to back up
  if [[ -L $target && $(readlink "$target") == "$DOTFILES_DIR"/* ]]; then continue; fi
  if [[ -d $target && ! -L $target ]] && [[ -z $(find "$target" ! -type d ! -lname "$DOTFILES_DIR/*" -print -quit) ]]; then
    continue  # a folder that only holds our own links
  fi
  mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
  mv "$target" "$BACKUP_DIR/$rel"   # moved, so old files never mix with the new configs
  info "$rel"
  backed_up=1
done
if ((backed_up)); then info "saved in ${BACKUP_DIR/#$HOME/~}"; else info "nothing to back up"; fi

# ---------------------------------------------------------------- 2. packages
mkdir -p "$BINDIR" "$OPT_ROOT"
export PATH="$BINDIR:$PATH"

step "Installing packages ($DISTRO)"
if [[ $DISTRO == macos ]]; then
  # --- command line tools (git, cc, make, yacc) ----------------------
  if ! xcode-select -p >/dev/null 2>&1; then
    info "Installing the Xcode Command Line Tools (a dialog will open)"
    xcode-select --install >/dev/null 2>&1 || true
    for _ in {1..100}; do xcode-select -p >/dev/null 2>&1 && break; sleep 3; done
  fi
  xcode-select -p >/dev/null 2>&1 || die "Command Line Tools are required. Run 'xcode-select --install', let it finish, then rerun this script."

  info "zsh (built into macOS) and git (Command Line Tools)"

  # --- prebuilt single-binary tools from GitHub releases (no Homebrew needed)
  info "downloading prebuilt binaries to ~/.local/bin"
  tag=$(gh_latest junegunn/fzf) \
    && fetch_bin "https://github.com/junegunn/fzf/releases/download/$tag/fzf-${tag#v}-darwin_${AMD_ARCH}.tar.gz" fzf || warn "fzf"
  tag=$(gh_latest sharkdp/bat) \
    && fetch_bin "https://github.com/sharkdp/bat/releases/download/$tag/bat-$tag-$RUST_TRIPLE.tar.gz" bat || warn "bat"
  tag=$(gh_latest BurntSushi/ripgrep) \
    && fetch_bin "https://github.com/BurntSushi/ripgrep/releases/download/$tag/ripgrep-$tag-$RUST_TRIPLE.tar.gz" rg || warn "ripgrep"
  tag=$(gh_latest sharkdp/fd) \
    && fetch_bin "https://github.com/sharkdp/fd/releases/download/$tag/fd-$tag-$RUST_TRIPLE.tar.gz" fd || warn "fd"
  tag=$(gh_latest lsd-rs/lsd) \
    && fetch_bin "https://github.com/lsd-rs/lsd/releases/download/$tag/lsd-$tag-$RUST_TRIPLE.tar.gz" lsd || warn "lsd"
  tag=$(gh_latest ajeetdsouza/zoxide) \
    && fetch_bin "https://github.com/ajeetdsouza/zoxide/releases/download/$tag/zoxide-${tag#v}-$RUST_TRIPLE.tar.gz" zoxide || warn "zoxide"
  tag=$(gh_latest jesseduffield/lazygit) \
    && fetch_bin "https://github.com/jesseduffield/lazygit/releases/download/$tag/lazygit_${tag#v}_darwin_${MAC_ARCH}.tar.gz" lazygit || warn "lazygit"
  tag=$(gh_latest cli/cli) \
    && fetch_bin "https://github.com/cli/cli/releases/download/$tag/gh_${tag#v}_macOS_${AMD_ARCH}.zip" gh || warn "gh"

  # --- neovim (a directory of files, so keep it together in ~/.local/opt) ---
  if have nvim; then
    info "nvim (already installed)"
  else
    tmp=$(mktemp -d)
    nvim_url="https://github.com/neovim/neovim/releases/latest/download/nvim-macos-$MAC_ARCH.tar.gz"
    if curl -fsSL -o "$tmp/nvim.tar.gz" "$nvim_url"; then
      tar -xzf "$tmp/nvim.tar.gz" -C "$tmp"
      nvim_dir=$(find "$tmp" -maxdepth 1 -type d -name 'nvim-macos-*' -print -quit)
      if [[ -n $nvim_dir ]]; then
        rm -rf "$OPT_ROOT/nvim"
        mv "$nvim_dir" "$OPT_ROOT/nvim"
        ln -sfn "$OPT_ROOT/nvim/bin/nvim" "$BINDIR/nvim"
        info "nvim"
      else
        warn "neovim: unexpected archive layout"
      fi
    else
      warn "neovim download failed ($nvim_url)"
    fi
    rm -rf "$tmp"
  fi

  # --- tmux from source ----------------------------------------------------
  if have tmux; then
    info "tmux (already installed)"
  else
    info "building tmux from source (no Homebrew needed)"
    build_tmux && info "tmux" || warn "tmux build failed; 'brew install tmux' is an easy fallback"
  fi

  # podman needs a VM on macOS; there is no plain-binary install, so leave it out.
  info "skipping podman (use Docker Desktop/OrbStack, or 'brew install podman' if you want it)"
  info "zsh, git, gh, neovim, tmux, fzf, zoxide, bat, ripgrep, fd, lazygit, lsd"

elif [[ $DISTRO == fedora ]]; then
  quiet $SUDO dnf install -y zsh git gh neovim tmux fzf zoxide bat ripgrep fd-find lazygit podman \
    curl unzip tar findutils fontconfig util-linux util-linux-script
  $SUDO dnf install -y lsd >/dev/null 2>&1 || warn "lsd not available (ls aliases fall back to ls)"
  if ((GUI)); then
    quiet $SUDO dnf install -y dnf-plugins-core
    quiet $SUDO dnf copr enable -y scottames/ghostty && quiet $SUDO dnf install -y ghostty \
      || warn "Ghostty not installed (community COPR scottames/ghostty)"
  fi
  info "zsh, git, gh, neovim, tmux, fzf, zoxide, bat, ripgrep, fd, lazygit, podman"
else
  export DEBIAN_FRONTEND=noninteractive
  quiet $SUDO apt-get update
  quiet $SUDO apt-get install -y zsh git neovim tmux fzf zoxide bat ripgrep fd-find lazygit podman \
    curl wget unzip tar ca-certificates fontconfig bsdutils
  $SUDO apt-get install -y lsd >/dev/null 2>&1 || warn "lsd not available (ls aliases fall back to ls)"
  # gh: the Ubuntu archive's version is too old to work, so use GitHub's official apt repo
  if ! have gh || [[ $(gh --version | head -1) == *" 2.4"[0-6]* ]]; then
    $SUDO mkdir -p -m 755 /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      | $SUDO tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
    $SUDO chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      | $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null
    quiet $SUDO apt-get update && quiet $SUDO apt-get install -y gh
  fi
  if ((GUI)); then
    $SUDO apt-get install -y ghostty >/dev/null 2>&1 || warn "Ghostty not installed (in the archive from Ubuntu 26.04)"
  fi
  # Ubuntu names these commands batcat and fdfind; give them their usual names
  have batcat && ln -sfn "$(command -v batcat)" "$HOME/.local/bin/bat"
  have fdfind && ln -sfn "$(command -v fdfind)" "$HOME/.local/bin/fd"
  info "zsh, git, gh, neovim, tmux, fzf, zoxide, bat, ripgrep, fd, lazygit, podman"
fi

# ascii-image-converter draws the logo on the nvim dashboard; it must match the host CPU.
# (A platform-specific binary like this must never be committed — get the right one here.)
if [[ $DISTRO == macos ]]; then
  AIC_PLAT=macOS; AIC_ARCH=$AMD_ARCH
else
  AIC_PLAT=Linux
  case $(uname -m) in
    x86_64|amd64)  AIC_ARCH=amd64 ;;
    aarch64|arm64) AIC_ARCH=arm64 ;;
    *)             AIC_ARCH="" ;;
  esac
fi
if [[ -n $AIC_ARCH ]]; then
  tag=$(gh_latest TheZoraiz/ascii-image-converter) \
    && fetch_bin "https://github.com/TheZoraiz/ascii-image-converter/releases/download/$tag/ascii-image-converter_${AIC_PLAT}_${AIC_ARCH}_64bit.tar.gz" ascii-image-converter \
    || warn "ascii-image-converter"
else
  warn "ascii-image-converter: no build for this architecture"
fi

# ---------------------------------------------------------------- 3. repo + links
step "Getting the dotfiles"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)
if [[ -n $here && -f $here/bootstrap.sh && -d $here/.git ]]; then
  DOTFILES_DIR=$here
  info "using $DOTFILES_DIR"
elif [[ -d $DOTFILES_DIR/.git ]]; then
  git -C "$DOTFILES_DIR" pull -q --ff-only || warn "couldn't update $DOTFILES_DIR (local changes?), using it as is"
  info "updated ${DOTFILES_DIR/#$HOME/~}"
else
  for try in 1 2 3; do  # a flaky connection shouldn't end the whole run
    git clone -q --depth 1 "$REPO_URL" "$DOTFILES_DIR" && break
    rm -rf "$DOTFILES_DIR"
    (( try < 3 )) || die "couldn't download the dotfiles (check your connection and run this again)"
    warn "download failed, trying again ($((try + 1))/3)"; sleep 3
  done
  info "cloned to ${DOTFILES_DIR/#$HOME/~}"
fi

step "Linking configs"
link_file() {  # link one file, replacing whatever is there (it's in the backup)
  local src=$1 dst=$2
  [[ -L $dst && $(readlink "$dst") == "$src" ]] && return 0
  mkdir -p "$(dirname "$dst")"
  rm -rf "$dst"
  ln -s "$src" "$dst"
}
for rel in "${LINKS[@]}"; do
  src="$DOTFILES_DIR/$rel"
  [[ -e $src ]] || continue
  if [[ -d $src ]]; then
    # link file by file into a real folder, so plugins and caches never end up in the repo
    [[ -L $HOME/$rel ]] && rm -f "$HOME/$rel"
    while IFS= read -r -d '' f; do
      link_file "$f" "$HOME/$rel/${f#"$src"/}"
    done < <(find "$src" -type f -print0)
  else
    link_file "$src" "$HOME/$rel"
  fi
  info "$rel"
done

# ---------------------------------------------------------------- 4. prompt
step "Choosing your prompt"
mkdir -p "$STATE_DIR"
current=$(cat "$STATE_DIR/prompt" 2>/dev/null || true)
if [[ -z $PROMPT_CHOICE ]]; then
  if [[ -n $current ]]; then
    PROMPT_CHOICE=$current
    info "keeping $current (change it with --prompt)"
  else
    info "All three look exactly the same:"
    info "  1) Powerlevel10k  (fast; on very limited support: no new features, most bugs won't be fixed)"
    info "  2) Starship       (actively maintained)"
    info "  3) Oh My Posh     (actively maintained)"
    ask "Pick 1, 2 or 3" 1
    case $REPLY in 2|starship) PROMPT_CHOICE=starship ;; 3|oh-my-posh) PROMPT_CHOICE=oh-my-posh ;; *) PROMPT_CHOICE=powerlevel10k ;; esac
  fi
fi
case $PROMPT_CHOICE in
  p10k|powerlevel10k) PROMPT_CHOICE=powerlevel10k ;;  # installed by zinit on the first zsh start
  starship)
    have starship || curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b "$BINDIR" >/dev/null ;;
  oh-my-posh|omp)
    PROMPT_CHOICE=oh-my-posh
    have oh-my-posh || curl -fsSL https://ohmyposh.dev/install.sh | bash -s -- -d "$BINDIR" >/dev/null ;;
  *) die "unknown prompt: $PROMPT_CHOICE (use powerlevel10k, starship or oh-my-posh)" ;;
esac
echo "$PROMPT_CHOICE" > "$STATE_DIR/prompt"
info "prompt: $PROMPT_CHOICE"

# ---------------------------------------------------------------- 5. git identity
step "Git"
[[ -n $GIT_NAME ]]  || GIT_NAME=$(git config --global user.name  || true)
[[ -n $GIT_EMAIL ]] || GIT_EMAIL=$(git config --global user.email || true)
[[ -n $GIT_NAME ]]  || { ask "Your name for Git commits" ""; GIT_NAME=$REPLY; }
[[ -n $GIT_EMAIL ]] || { ask "Your email for Git commits" ""; GIT_EMAIL=$REPLY; }
[[ -n $GIT_NAME ]]  && git config --global user.name "$GIT_NAME"
[[ -n $GIT_EMAIL ]] && git config --global user.email "$GIT_EMAIL"
git config --global init.defaultBranch main
info "${GIT_NAME:-"(no name set)"} <${GIT_EMAIL:-"no email set"}>, default branch main"

# ---------------------------------------------------------------- 6. plugins, font, shell
step "Plugins"
TPM="$HOME/.config/tmux/plugins/tpm"
[[ -d $TPM ]] || git clone -q --depth 1 https://github.com/tmux-plugins/tpm "$TPM"
if timeout_run 300 "$TPM/bin/install_plugins" >/dev/null 2>&1; then
  info "tmux plugins"
else
  warn "tmux plugins: some didn't install; press Ctrl-Space then I inside tmux to finish"
fi
# start zsh once (in a pseudo-terminal, up to its first prompt) so zinit downloads every plugin
# and the prompt now, instead of on your first login
if [[ $DISTRO == macos ]]; then
  printf 'exit\n' | TERM=${TERM:-xterm-256color} timeout_run 300 script -q /dev/null zsh -i >/dev/null 2>&1 || true
elif have script; then
  printf 'exit\n' | TERM=${TERM:-xterm-256color} timeout_run 300 script -qec 'zsh -i' /dev/null >/dev/null 2>&1 || true
else
  timeout_run 300 zsh -ic 'exit' </dev/null >/dev/null 2>&1 || true
fi
# Powerlevel10k's gitstatusd helper (otherwise it's downloaded, with a message, on your first prompt)
gitstatus_install="$HOME/.local/share/zinit/plugins/romkatv---powerlevel10k/gitstatus/install"
if [[ $PROMPT_CHOICE == powerlevel10k && -f $gitstatus_install ]]; then
  timeout_run 120 sh "$gitstatus_install" >/dev/null 2>&1 || true
fi
info "zsh plugins"

if ((GUI)); then
  tmp=$(mktemp -d)
  if curl -fsSL -o "$tmp/JetBrainsMono.zip" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip; then
    if [[ $DISTRO == macos ]]; then
      font_dir="$HOME/Library/Fonts/JetBrainsMono"
      mkdir -p "$font_dir"
      quiet unzip -q -o "$tmp/JetBrainsMono.zip" -d "$tmp/font"
      cp -f "$tmp"/font/*.[tT][tT][fF] "$font_dir/" 2>/dev/null || true
      info "JetBrains Mono Nerd Font"
    else
      font_dir="$HOME/.local/share/fonts/JetBrainsMono"
      if [[ ! -d $font_dir ]]; then
        mkdir -p "$font_dir" && unzip -q -o "$tmp/JetBrainsMono.zip" -d "$font_dir" && fc-cache -f "$font_dir" >/dev/null \
          && info "JetBrains Mono Nerd Font"
      fi
    fi
  else
    warn "couldn't install the JetBrains Mono Nerd Font"
  fi
  rm -rf "$tmp"

  # Ghostty: on Linux it comes from the package manager; on macOS grab the official (signed) dmg
  if [[ $DISTRO == macos ]]; then
    dmg_url=$(curl -fsSL https://ghostty.org/download 2>/dev/null \
      | grep -o 'https://release\.files\.ghostty\.org/[^" ]*Ghostty\.dmg' | head -1) || true
    if [[ -n $dmg_url ]]; then
      tmp=$(mktemp -d)
      if curl -fsSL -o "$tmp/Ghostty.dmg" "$dmg_url"; then
        mkdir -p "$HOME/Applications" "$tmp/mnt"
        if hdiutil attach -quiet -nobrowse -readonly -mountpoint "$tmp/mnt" "$tmp/Ghostty.dmg" >/dev/null 2>&1; then
          if [[ -d "$tmp/mnt/Ghostty.app" ]]; then
            rm -rf "$HOME/Applications/Ghostty.app"
            cp -R "$tmp/mnt/Ghostty.app" "$HOME/Applications/" \
              && xattr -dr com.apple.quarantine "$HOME/Applications/Ghostty.app" 2>/dev/null || true
            info "Ghostty (installed to ~/Applications)"
          else
            warn "Ghostty: the dmg didn't contain Ghostty.app"
          fi
          hdiutil detach -quiet "$tmp/mnt" >/dev/null 2>&1 || true
        else
          warn "Ghostty: could not mount the dmg"
        fi
      else
        warn "Ghostty: download failed"
      fi
      rm -rf "$tmp"
    else
      warn "Ghostty: install it from https://ghostty.org/download (drag the app to Applications)"
    fi
  fi
fi

if [[ $DISTRO == macos ]]; then
  [[ -x /bin/zsh ]] && zsh_path=/bin/zsh || zsh_path=$(command -v zsh)
  current_shell=$(dscl . -read "/Users/$USER" UserShell 2>/dev/null | awk '{print $2}')
  if [[ -n $current_shell && $current_shell != */zsh && $current_shell != zsh ]]; then
    step "Making zsh your shell"
    if [[ -n ${SUDO:-} ]]; then $SUDO chsh -s "$zsh_path" "$USER" && info "done (log out and back in)" || warn "run: chsh -s $zsh_path"
    else chsh -s "$zsh_path" "$USER" 2>/dev/null && info "done (log out and back in)" || warn "run: chsh -s $zsh_path"; fi
  fi
else
  zsh_path=$(command -v zsh)
  if [[ $(getent passwd "$USER" | cut -d: -f7) != "$zsh_path" ]]; then
    step "Making zsh your shell"
    $SUDO chsh -s "$zsh_path" "$USER" && info "done (log out and back in)" || warn "run: chsh -s $zsh_path"
  fi
fi

printf '\n%s✓ dev environment ready%s\n' "$green$bold" "$reset"
printf '  Start a new terminal, or run: exec zsh\n'
if [[ $DISTRO == macos ]]; then
  printf '  Everything lives in ~/.local — no Homebrew required.\n'
fi
((backed_up)) && printf '  Your old configs are in %s\n' "${BACKUP_DIR/#$HOME/~}"
exit 0
