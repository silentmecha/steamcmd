#!/usr/bin/env bash
#
# steam-update-check
#
# Checks whether a newer Steam build exists for the installed game server.
#
# Output and exit codes:
#   "true"  + exit 0  -> a newer build is available (update needed)
#   "false" + exit 1  -> already up to date, OR we could not tell
#
# If we cannot tell (API down, manifest missing, etc.) we deliberately
# report "false" so an unknown state never triggers a rebuild. The reason
# is printed to stderr so it still shows up in logs.
#
# Required environment variables:
#   STEAMAPP_ID        Steam app ID of the game server (numbers only)
#   STEAMAPPDIR        Install directory (used by steam-buildid)
#
# Optional environment variables:
#   STEAMAPP_BRANCH    Steam branch to compare against (default: public)

# Treat unset variables as errors, and make a pipeline fail if ANY command
# in it fails (not just the last one).
set -uo pipefail

BRANCH="${STEAMAPP_BRANCH:-public}"


# ---------------------------------------------------------------------
# Step 1: Make sure we were given a valid app ID.
# ---------------------------------------------------------------------
if [[ ! "${STEAMAPP_ID:-}" =~ ^[0-9]+$ ]]; then
    echo "steam-update-check: STEAMAPP_ID is unset or not a number" >&2
    printf 'false\n'
    exit 1
fi


# ---------------------------------------------------------------------
# Step 2: Ask the Steam API for the latest build ID.
#
# curl: -f fail on HTTP errors, -s quiet, -S still show errors,
#       -L follow redirects. The timeouts stop us hanging forever.
# jq:   pull out .data.<appid>.depots.branches.<branch>.buildid
#       (-e makes jq fail if the value is missing or null)
# ---------------------------------------------------------------------
if ! CURRENT_BUILD_ID="$(
    curl -fsSL --connect-timeout 10 --max-time 30 --retry 2 \
        "https://api.steamcmd.net/v1/info/${STEAMAPP_ID}" |
    jq -er --arg id "${STEAMAPP_ID}" --arg branch "${BRANCH}" \
        '.data[$id].depots.branches[$branch].buildid'
)"; then
    echo "steam-update-check: could not fetch the latest build ID" >&2
    printf 'false\n'
    exit 1
fi

# The build ID must be a plain number.
if [[ ! "${CURRENT_BUILD_ID}" =~ ^[0-9]+$ ]]; then
    echo "steam-update-check: invalid latest build ID: ${CURRENT_BUILD_ID}" >&2
    printf 'false\n'
    exit 1
fi


# ---------------------------------------------------------------------
# Step 3: Read the build ID that is installed right now.
# (steam-buildid reads it from the game's appmanifest file.)
# ---------------------------------------------------------------------
if ! INSTALLED_BUILD_ID="$(steam-buildid 2>/dev/null)"; then
    echo "steam-update-check: could not read the installed build ID" >&2
    printf 'false\n'
    exit 1
fi

# The build ID must be a plain number.
if [[ ! "${INSTALLED_BUILD_ID}" =~ ^[0-9]+$ ]]; then
    echo "steam-update-check: invalid installed build ID: ${INSTALLED_BUILD_ID}" >&2
    printf 'false\n'
    exit 1
fi


# ---------------------------------------------------------------------
# Step 4: Compare. Different build IDs means an update is available.
# ---------------------------------------------------------------------
if [[ "${INSTALLED_BUILD_ID}" != "${CURRENT_BUILD_ID}" ]]; then
    printf 'true\n'
    exit 0
fi

# Same build ID: nothing to do.
printf 'false\n'
exit 1
