#!/bin/bash
# install.sh — make `speak` available. Safe to run repeatedly.
#
#   ./install.sh                  add (or update) a `speak` alias in ~/.zshrc          [default]
#   ./install.sh --bin [DIR]      put a `speak` command in DIR instead (default ~/.local/bin):
#                                 a small launcher script that runs the interpreter
#   ./install.sh --zshrc FILE     edit FILE instead of ~/.zshrc
#   ./install.sh --uninstall      remove what was installed
#
# speak always runs through the swift interpreter (`swift <this folder>/speak.swift`): a compiled binary
# cannot see the neural voices (see README).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"

mode=alias; bindir="$HOME/.local/bin"; zshrc="$HOME/.zshrc"; uninstall=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bin) mode=bin; if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then bindir="$2"; shift; fi ;;
    --zshrc) zshrc="$2"; shift ;;
    --uninstall) uninstall=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown option: $1"; exit 1 ;;
  esac
  shift
done

BEGIN="# >>> speak >>>"; END="# <<< speak <<<"

if [ "$uninstall" = 1 ]; then
  if [ -f "$zshrc" ] && grep -qF "$BEGIN" "$zshrc"; then
    awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$zshrc" > "$zshrc.tmp.$$" && mv "$zshrc.tmp.$$" "$zshrc"
    echo "removed the speak block from $zshrc"
  fi
  if [ -e "$bindir/speak" ] || [ -L "$bindir/speak" ]; then rm -f "$bindir/speak"; echo "removed $bindir/speak"; fi
  exit 0
fi

command -v swift >/dev/null || { echo "swift not found: install Xcode or the Command Line Tools (xcode-select --install)"; exit 1; }

target="swift $ROOT/speak.swift"

if [ "$mode" = bin ]; then
  mkdir -p "$bindir"
  rm -f "$bindir/speak"
  printf '#!/bin/bash\nexec swift "%s/speak.swift" "$@"\n' "$ROOT" > "$bindir/speak"
  chmod +x "$bindir/speak"
  echo "installed $bindir/speak"
  case ":$PATH:" in *":$bindir:"*) ;; *) echo "add $bindir to PATH:  export PATH=\"$bindir:\$PATH\"" ;; esac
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
