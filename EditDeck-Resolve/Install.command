#!/bin/bash
# Installs Edit Deck into DaVinci Resolve's Scripts menu (Workspace › Scripts › Edit Deck). No password needed.
cd "$(dirname "$0")"
DEST="$HOME/Library/Application Support/Blackmagic Design/DaVinci Resolve/Fusion/Scripts/Utility"
mkdir -p "$DEST"
cp "Edit Deck.lua" "$DEST/Edit Deck.lua"
echo "Installed to: $DEST"
echo "Open DaVinci Resolve → Workspace › Scripts › Edit Deck."
echo "(If Resolve was open, restart it once.)"
