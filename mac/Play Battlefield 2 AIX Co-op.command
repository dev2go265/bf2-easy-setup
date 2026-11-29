#!/bin/zsh
# Battlefield 2 with the AIX 2.0 co-op bot mod (Easy Setup). Checks GitHub for updates and applies them on screen, checks the game, then starts it.
P="$HOME/Library/Application Support/BF2 Easy Setup/scripts/mac/play.sh"
[[ -f "$P" ]] || { echo "Easy Setup is not installed on this Mac. Run 'Install Battlefield 2.command' from the Easy Setup folder."; read -k1; exit 1; }
exec /bin/zsh "$P" --aix
