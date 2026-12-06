#!/bin/bash
# Removes the Edit Deck panel. Your library, assets, presets and projects are NOT touched.
echo "Removing Edit Deck… (your Mac password may be needed)"
sudo rm -rf "/Library/Application Support/Adobe/CEP/extensions/com.editdeck.panel"
rm -rf "$HOME/Library/Application Support/Adobe/CEP/extensions/com.editdeck.panel"
sudo pkgutil --forget com.editdeck.panel >/dev/null 2>&1
echo "Done. Restart Premiere Pro."
