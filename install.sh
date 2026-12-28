#!/bin/zsh
# Puts the newest build in Applications and opens it. Builds first if there is none.
# Another folder can be given for testing: ./install.sh /some/folder
set -e
cd "${0:h}"
folder="${1:-/Applications}"
new="build/Clean Storage.app"
app="$folder/Clean Storage.app"
waiting="$folder/.Clean Storage (new).app"

[[ -d "$new" ]] || ./build.sh
codesign --verify --strict "$new"

# The new copy is in place before the old one goes, so a failed copy changes nothing.
rm -rf "$waiting"
ditto "$new" "$waiting"

running="$app/Contents/MacOS/CleanStorage"
pkill -f "^$running" || true
for _ in {1..20}; do pgrep -f "^$running" >/dev/null || break; sleep 0.25; done
if pgrep -f "^$running" >/dev/null; then
    rm -rf "$waiting"
    echo "Clean Storage is still open. Quit it and run this again."
    exit 1
fi

rm -rf "$app"
mv "$waiting" "$app"
open "$app"
echo "Installed $app"
echo "If it says macOS is hiding some folders, turn Full Disk Access off and on again for Clean Storage."
