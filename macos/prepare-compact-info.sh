#!/bin/sh
# Render the Info.plist from the version compiled into GhosttyKit.
set -eu
IFS= read -r version < "$1"
release=${version%%[-+]*}
if ! printf '%s\n' "$release" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "Invalid Ghostty version in $1" >&2
    exit 1
fi

/usr/bin/plutil -convert xml1 -o "$3" "$2"
/usr/bin/plutil -replace CFBundleShortVersionString -string "$release" "$3"
/usr/bin/plutil -replace CFBundleGetInfoString -string "$version" "$3"
