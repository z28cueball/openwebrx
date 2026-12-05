#!/bin/bash
set -euo pipefail

REPO_URL="https://linux.robnoll.com/apt"  # repo base URL, no trailing slash; used to find the last rebuild number
URL_DISTROS="bookworm trixie"           # distro folders to check at that URL
REPO_SCRIPTS="$HOME/owrx-rjn-repo"      # folder holding update.sh and repo.conf

# Go to the fork's folder, where this script lives (cd "$(dirname "$0")")
cd "$(dirname "$0")"

# Put the changelog back when the script ends, even if the build fails (trap '<command>' EXIT)
trap 'git checkout -- debian/changelog' EXIT

# Read the upstream version from the changelog before changing it (dpkg-parsechangelog -S <field>)
UPSTREAM=$(dpkg-parsechangelog -S Version)

# Find the highest +rn number of this upstream version in each distro's Packages index; stop if one can't be read (curl -fsSL <url>)
LAST=0
for d in $URL_DISTROS; do
    PKGS=$(curl -fsSL "$REPO_URL/$d/Packages") || { echo "could not read $REPO_URL/$d/Packages; nothing was built"; exit 1; }
    N=$(echo "$PKGS" | awk -v up="$UPSTREAM+rn" '/^Package: /{p=$2} /^Version: /{if (p=="openwebrx" && index($2, up)==1) print substr($2, length(up)+1)}' | sort -n | tail -1)
    if [ -n "$N" ] && [ "$N" -gt "$LAST" ]; then LAST=$N; fi
done

# Use the next number up, or 1 if this upstream version isn't in the repo yet ($((<math>)))
RN=$((LAST + 1))

# Add +rn<N> inside the parentheses on line 1 of the changelog (sed -i '<line>s/<find>/<replace>/' <file>)
sed -i "1s/(\([^)]*\))/(\1+rn$RN)/" debian/changelog

# Read the new version and the deb's filename (dpkg-parsechangelog -S <field>)
VERSION=$(dpkg-parsechangelog -S Version)
DEB="openwebrx_${VERSION}_all.deb"
echo "building $DEB"

# Skip the package's unit tests during the build; they need python3-csdr, which the build machine may not have (export DEB_BUILD_OPTIONS=nocheck)
export DEB_BUILD_OPTIONS=nocheck

# Build the deb; skips signing and the build-dependency check, writes the deb one folder up (dpkg-buildpackage -us -uc -b -d)
dpkg-buildpackage -us -uc -b -d

# Put the changelog back now that the build is done (git checkout -- <file>)
git checkout -- debian/changelog

# If update.sh or repo.conf is missing, stop here with a notice (-f = file exists)
if [ ! -f "$REPO_SCRIPTS/update.sh" ] || [ ! -f "$REPO_SCRIPTS/repo.conf" ]; then
    echo "NOTICE: $DEB was built in $(dirname "$PWD"), but the repo was NOT updated (no update.sh/repo.conf in $REPO_SCRIPTS)"
    exit 0
fi

# Load REPO and DISTROS from the repo's settings file (. <file>)
. "$REPO_SCRIPTS/repo.conf"

# If any distro folder is missing, stop here with a notice (-d = directory exists)
for d in $DISTROS; do
    if [ ! -d "$REPO/$d" ]; then
        echo "NOTICE: $DEB was built in $(dirname "$PWD"), but the repo was NOT updated (no $REPO/$d)"
        exit 0
    fi
done

# Copy the new deb into each distro folder (cp <file> <dir>)
for d in $DISTROS; do cp "../$DEB" "$REPO/$d/"; done

# Rebuild the repo indexes and re-sign; asks for the key passphrase (<path>/update.sh)
"$REPO_SCRIPTS/update.sh"
