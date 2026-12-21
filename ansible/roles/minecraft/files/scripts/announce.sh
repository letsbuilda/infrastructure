#!/bin/bash
# Post-backup hook for the itzg/mc-backup containers. Called as
#   announce.sh <backup exit code> <backup log path>
# A failed backup is always reported. A successful one is announced, with a
# download link, only when ANNOUNCE_DOWNLOAD is "true".
#
# Every failure in here is logged and swallowed: a non-zero exit would stop
# the backup loop, the container would restart, and it would back up again.
set -uo pipefail

status="${1:-1}"
remote="${RCLONE_REMOTE}:${RCLONE_DEST_DIR}"

post() {
    jq --null-input --arg content "$1" '{content: $content, allowed_mentions: {parse: []}}' |
        curl --fail --silent --show-error --max-time 30 \
            --header 'Content-Type: application/json' --data-binary @- \
            "${DISCORD_WEBHOOK_URL}" >/dev/null ||
        echo "announce: could not post to Discord" >&2
}

if [[ "${status}" -ne 0 ]]; then
    post ":warning: The Minecraft \`${BACKUP_NAME}\` backup failed (exit code ${status})."
    exit 0
fi

if [[ "${ANNOUNCE_DOWNLOAD:-false}" != "true" ]]; then
    exit 0
fi

# Archive names end in a timestamp, so the last one sorted is the one just uploaded
if ! newest=$(rclone lsf --files-only --include "${BACKUP_NAME}-*" "${remote}" | sort | tail -n 1) || [[ -z "${newest}" ]]; then
    echo "announce: no archive found in ${remote}" >&2
    exit 0
fi

# Signed with the bucket key, so the bucket stays private. S3 signatures last
# at most 7 days, which is also when the archive is pruned.
if ! url=$(rclone link --expire 167h "${remote}/${newest}"); then
    echo "announce: could not create a download link for ${newest}" >&2
    exit 0
fi

size=$(rclone size --json --include "${newest}" "${remote}" | jq --raw-output '.bytes // 0' | numfmt --to=iec --suffix=B) || size="unknown size"

post ":package: This week's world download is ready: [${newest}](${url}) (${size}). The link works for 7 days."
exit 0
