#!/bin/bash
set -euo pipefail

RN=1                                    # your rebuild number for this upstream version
REPO_SCRIPTS="$HOME/owrx-rjn-repo"      # folder holding update.sh and repo.conf

# Go to the fork's folder, where this script lives (cd "$(dirname "$0")")
cd "$(dirname "$0")"

# Put the changelog back when the script ends, even if the build fails (trap '<command>' EXIT)
trap 'git checkout -- debian/changelog' EXIT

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
