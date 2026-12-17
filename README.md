# dotfiles
This repository contains my personal configuration files and scripts for optimizing my development environment. Includes settings for Bash, Vim, ZSH, and more. Easily back up, synchronize, and customize your environment.

## One command (macOS, Fedora and Ubuntu)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Ye-Myint-Oo/dotfiles/main/bootstrap.sh)
```

Read [`bootstrap.sh`](bootstrap.sh) before you run it. It:

1. **backs up** every config it's about to replace to `~/.dotfiles-backup/<date>/` (nothing is deleted),
2. installs the tools:
   - macOS: straight from GitHub releases into `~/.local` — **no Homebrew required** (macOS is UNIX; brew is just an optional extra). It installs the Xcode Command Line Tools, then zsh, git, gh, neovim, tmux, fzf, zoxide, bat, ripgrep, fd, lazygit, lsd (and Ghostty + the JetBrains Mono Nerd Font).
   - Fedora (`dnf`) / Ubuntu (`apt`): zsh, git, gh, neovim, tmux, fzf, zoxide, bat, ripgrep, fd, lazygit, podman (and Ghostty + the JetBrains Mono Nerd Font on a desktop),
3. clones this repo to `~/dotfiles` and links the dev configs (zsh, nvim, tmux, ghostty, kitty, lazygit, yazi, the prompts),
4. asks which **prompt** you want. All three look exactly the same:
   - **Powerlevel10k** (my prompt; on [very limited support](https://github.com/romkatv/powerlevel10k): no new features, most bugs won't be fixed)
   - **Starship** (`.config/starship/starship.toml`)
   - **Oh My Posh** (`.config/oh-my-posh/p10k-pure.omp.toml`)
5. asks for your Git name and email (never stored in this repo),
6. installs the tmux and zsh plugins and makes zsh your shell.

It's safe to run again. Options: `--prompt powerlevel10k|starship|oh-my-posh`, `--name`, `--email`, `--yes` (no questions), `--no-gui`.

Switch prompts later: `echo starship > ~/.local/state/dotfiles/prompt` (or `powerlevel10k`, `oh-my-posh`), then open a new terminal.

## Manual install with GNU Stow

You need Git, fzf, Stow and zsh.

```bash
git clone https://github.com/Ye-Myint-Oo/dotfiles.git
cd dotfiles
stow .
```

This links everything, including the desktop configs (Sway, Waybar, Rofi).

The desktop configs also need: `sway`, `waybar`, `rofi` (the Wayland build; on older Ubuntu/Fedora it is the `rofi-wayland` package), `dunst`, `jq` (the notification center), `swaylock`, `swayidle`, Font Awesome 7 (Waybar and Rofi icons) and, optionally, `playerctl` (the power menu pauses media before suspend).

## What's inside `.config/`

`bootstrap.sh` only links the **dev-environment** configs. The Linux **desktop** configs (Sway, Waybar, Rofi…) are left untouched by the installer and are only applied with `stow .`.

| Path | Purpose | Auto-installed by `bootstrap.sh`? |
| --- | --- | --- |
| `.zshrc`, `.p10k.zsh` (repo root) | Zsh shell config + Powerlevel10k prompt | ✅ Yes |
| `.config/zsh` | Prompt + syntax-highlighting theme files sourced by `.zshrc` | ✅ Yes |
| `.config/starship` | Starship prompt theme (`starship.toml`) | ✅ Yes |
| `.config/oh-my-posh` | Oh My Posh prompt theme (`.omp.toml`) | ✅ Yes |
| `.config/nvim` | Neovim config (Lua + lazy.nvim plugins) | ✅ Yes |
| `.config/tmux/tmux.conf` | Tmux config | ✅ Yes |
| `.config/ghostty` | Ghostty terminal — config + custom themes | ✅ Yes |
| `.config/kitty` | Kitty terminal config | ✅ Yes |
| `.config/lazygit` | Lazygit UI config | ✅ Yes |
| `.config/yazi` | Yazi file manager config | ✅ Yes |
| `.config/alias` | Zsh aliases (⚠️ not sourced by `.zshrc`) | ❌ No |
| `.config/sway` | Sway window manager (Linux Wayland) | ❌ No |
| `.config/waybar` | Waybar status bar (Linux) | ❌ No |
| `.config/waybar_1` | Alternate Waybar theme (⚠️ unused) | ❌ No |
| `.config/rofi` | Rofi launcher / powermenu / notification center (Linux) | ❌ No |
| `.config/dunst` | Dunst notification daemon (Linux) | ❌ No |
| `.config/swaylock` | Swaylock lock screen (Linux) | ❌ No |
| `.config/backgrounds` | Wallpapers for the Sway desktop (Linux) | ❌ No |

Notes:

- **✅ Yes** = linked into `~` by `bootstrap.sh` on every platform (macOS, Fedora, Ubuntu).
- **❌ No** = part of the Sway/Wayland desktop stack — Linux-only, installed only via `stow .`.
- **`.config/alias`** and **`.config/waybar_1`** aren't referenced by anything right now (the first isn't sourced by `.zshrc`, the second isn't referenced by Sway), so they're safe candidates to remove when you tidy up.

## Contributing

If you have any suggestions or find any bugs, please open an issue or pull request on GitHub.

## Credits

This repository is a fork of [CodeOpsHQ/dotfiles](https://github.com/CodeOpsHQ/dotfiles), created and maintained by the CodeOps HQ team. All credit for the original configuration files, the [`bootstrap.sh`](bootstrap.sh) script, and the Sway/Waybar/Rofi desktop setup goes to them. This fork adds full automatic macOS installation without Homebrew.

## License

This repository is released under the [MIT License](LICENSE).
