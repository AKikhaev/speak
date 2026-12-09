#!/bin/bash
# install.sh — make `speak` available. Safe to run repeatedly.
#
#   ./install.sh                  if Homebrew is installed, install `speak` with it
#                                 (into Homebrew's bin); otherwise put `speak` in ~/.local/bin
#   ./install.sh --bin [DIR]      put `speak` in DIR instead (default ~/.local/bin), without Homebrew
#   ./install.sh --alias          add (or update) a `speak` alias in ~/.zshrc
#   ./install.sh --zshrc FILE     with --alias, edit FILE instead of ~/.zshrc
#   ./install.sh --uninstall      remove the Homebrew install and ~/.local/bin/speak
#
# speak.swift starts with `#!/usr/bin/swift`, so the installed command runs through the swift interpreter.
# A compiled binary cannot see the neural voices (see README).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

mode=auto; bindir="$HOME/.local/bin"; zshrc="$HOME/.zshrc"; uninstall=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bin) mode=bin; if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then bindir="$2"; shift; fi ;;
    --alias) mode=alias ;;
    --zshrc) zshrc="$2"; shift ;;
    --uninstall) uninstall=1 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "unknown option: $1"; exit 1 ;;
  esac
  shift
done

BEGIN="# >>> speak >>>"; END="# <<< speak <<<"
LOCAL_TAP="akikhaev/speak-local"

have_brew() { command -v brew >/dev/null 2>&1; }

brew_speak_installed() {
  have_brew && brew list --formula speak >/dev/null 2>&1
}

remove_local_copy() {
  local dir="$1"
  if [ -e "$dir/speak" ] || [ -L "$dir/speak" ]; then
    rm -f "$dir/speak"
    echo "removed $dir/speak"
  fi
}

install_local_copy() {
  local dir="$1"
  mkdir -p "$dir"
  rm -f "$dir/speak"
  cp "$ROOT/speak.swift" "$dir/speak"
  chmod +x "$dir/speak"
  echo "installed $dir/speak"
  case ":$PATH:" in *":$dir:"*) ;; *) echo "add $dir to PATH:  export PATH=\"$dir:\$PATH\"" ;; esac
}

install_with_brew() {
  local stage tapdir version sha
  stage="$(mktemp -d "${TMPDIR:-/tmp}/speak-brew.XXXXXX")"
  mkdir -p "$stage/src/speak" "$stage/tap/Formula"
  cp "$ROOT/speak.swift" "$stage/src/speak/"
  tar -C "$stage/src" -czf "$stage/speak.tar.gz" speak
  sha="$(shasum -a 256 "$stage/speak.tar.gz" | awk '{print $1}')"
  version="$(sed -n 's/^let speakVersion = "\(.*\)"/\1/p' "$ROOT/speak.swift" | head -1)"
  [ -n "$version" ] || version="0.0.0"

  # Build a formula for this checkout, so Homebrew installs the local files.
  awk -v url="file://$stage/speak.tar.gz" -v version="$version" -v sha="$sha" '
    $1 == "head" {
      print "  url \"" url "\""
      print "  version \"" version "\""
      print "  sha256 \"" sha "\""
      next
    }
    { print }
  ' "$ROOT/Formula/speak.rb" > "$stage/tap/Formula/speak.rb"

  git -C "$stage/tap" init -q
  git -C "$stage/tap" add Formula/speak.rb
  git -C "$stage/tap" -c user.email=speak@localhost -c user.name=speak commit -qm "speak local formula"

  if brew tap | grep -qx "$LOCAL_TAP"; then
    brew untap "$LOCAL_TAP" >/dev/null
  fi
  HOMEBREW_NO_AUTO_UPDATE=1 brew tap "$LOCAL_TAP" "$stage/tap" >/dev/null

  if brew_speak_installed; then
    HOMEBREW_NO_AUTO_UPDATE=1 brew uninstall speak >/dev/null
  fi
  HOMEBREW_NO_AUTO_UPDATE=1 brew install "$LOCAL_TAP/speak"
  echo "installed $(brew --prefix)/bin/speak"

  # A copy in ~/.local/bin comes earlier in PATH and would hide the Homebrew command.
  if [ -L "$HOME/.local/bin/speak" ] || [ -f "$HOME/.local/bin/speak" ]; then
    if [ -L "$HOME/.local/bin/speak" ] && [ "$(readlink "$HOME/.local/bin/speak")" = "$ROOT/speak.swift" ]; then
      rm -f "$HOME/.local/bin/speak"
      echo "removed $HOME/.local/bin/speak so it does not hide the Homebrew command"
    elif [ -f "$HOME/.local/bin/speak" ] && cmp -s "$HOME/.local/bin/speak" "$ROOT/speak.swift"; then
      rm -f "$HOME/.local/bin/speak"
      echo "removed $HOME/.local/bin/speak so it does not hide the Homebrew command"
    fi
  fi
  rm -rf "$stage"
}

if [ "$uninstall" = 1 ]; then
  if [ -f "$zshrc" ] && grep -qF "$BEGIN" "$zshrc"; then
    awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$zshrc" > "$zshrc.tmp.$$" && mv "$zshrc.tmp.$$" "$zshrc"
    echo "removed the speak block from $zshrc"
  fi
  if [ "$mode" = bin ]; then
    remove_local_copy "$bindir"
  else
    if brew_speak_installed; then
      HOMEBREW_NO_AUTO_UPDATE=1 brew uninstall speak
      echo "removed the Homebrew install of speak"
    fi
    if have_brew && brew tap | grep -qx "$LOCAL_TAP"; then
      brew untap "$LOCAL_TAP" >/dev/null || true
    fi
    remove_local_copy "$HOME/.local/bin"
  fi
  exit 0
fi

command -v swift >/dev/null || { echo "swift not found: install Xcode or the Command Line Tools (xcode-select --install)"; exit 1; }

target="swift $ROOT/speak.swift"

if [ "$mode" = auto ]; then
  if have_brew; then
    install_with_brew
  else
    install_local_copy "$HOME/.local/bin"
  fi
  exit 0
fi

if [ "$mode" = bin ]; then
  install_local_copy "$bindir"
  exit 0
fi

# alias mode: replace the marked block, else an existing `alias speak=` line in place, else append
line="alias speak='$target'"
touch "$zshrc"
if grep -qF "$BEGIN" "$zshrc"; then
  awk -v b="$BEGIN" -v e="$END" -v l="$line" '
    $0==b{print; print l; skip=1; next}
    $0==e{skip=0}
    !skip{print}' "$zshrc" > "$zshrc.tmp.$$" && mv "$zshrc.tmp.$$" "$zshrc"
elif grep -q '^alias speak=' "$zshrc"; then
  awk -v l="$line" '/^alias speak=/{print l; next} {print}' "$zshrc" > "$zshrc.tmp.$$" && mv "$zshrc.tmp.$$" "$zshrc"
else
  printf '\n%s\n%s\n%s\n' "$BEGIN" "$line" "$END" >> "$zshrc"
fi
echo "alias set in $zshrc:  $line"
echo "open a new terminal or run: source $zshrc"
echo "tip (zsh): add 'setopt NO_BANG_HIST' to $zshrc so \"Done! What's next?\" works in double quotes"
