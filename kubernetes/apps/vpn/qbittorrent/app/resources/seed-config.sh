#!/usr/bin/env bash
# Writes qBittorrent.conf once, on an empty config PVC; afterwards qBittorrent owns the file.
# The [Preferences] section is last in the seed, so the appended password hash lands in it.
set -euo pipefail

conf=/config/qBittorrent/qBittorrent.conf
if [[ -f "${conf}" ]]; then
    echo "${conf} exists, not seeding"
    exit 0
fi

mkdir -p "${conf%/*}"
cp /seed/qBittorrent.conf "${conf}.tmp"
printf 'WebUI\\Password_PBKDF2="%s"\n' "${QBT_WEBUI_PASSWORD_PBKDF2}" >> "${conf}.tmp"
mv "${conf}.tmp" "${conf}"
echo "seeded ${conf}"
