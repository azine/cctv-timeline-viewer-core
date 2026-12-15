#!/usr/bin/env bash
# Deploy the PHP shared-host backend and its frontend over SSH.
#
# Required .env.prod.local values:
#   REMOTE_HOST=example.com
#   REMOTE_USER=deploy-user
#   REMOTE_DIR=/home/deploy-user/apps/cctv-timeline-viewer-core
#
# Optional values:
#   REMOTE_PORT=22
#   PHP_BIN=php
#   INDEX_DAYS=1

set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
env_file="$project_dir/.env.prod.local"

if [[ ${GITHUB_ACTIONS:-} != true ]]; then
    if [[ ! -f "$env_file" ]]; then
        printf 'Missing %s. Create it with REMOTE_HOST, REMOTE_USER and REMOTE_DIR.\n' "$env_file" >&2
        exit 1
    fi
    # shellcheck disable=SC1090
    source "$env_file"
fi

: "${REMOTE_HOST:?Set REMOTE_HOST (SSH_HOST in GitHub)}"
: "${REMOTE_USER:?Set REMOTE_USER (SSH_USER in GitHub)}"
: "${REMOTE_DIR:?Set REMOTE_DIR (TARGET_DIR in GitHub)}"

if [[ "$REMOTE_DIR" != /* ]]; then
    printf 'REMOTE_DIR must be an absolute path: %s\n' "$REMOTE_DIR" >&2
    exit 1
fi

php_bin="${PHP_BIN:-php}"
index_days="${INDEX_DAYS:-1}"
if ! [[ "$index_days" =~ ^[1-9][0-9]*$ ]]; then
    printf 'INDEX_DAYS must be a positive integer: %s\n' "$index_days" >&2
    exit 1
fi

remote_target="$REMOTE_USER@$REMOTE_HOST"
ssh_options=()
if [[ -n "${REMOTE_PORT:-}" ]]; then
    if ! [[ "$REMOTE_PORT" =~ ^[1-9][0-9]*$ ]]; then
        printf 'REMOTE_PORT must be a positive integer: %s\n' "$REMOTE_PORT" >&2
        exit 1
    fi
    ssh_options+=(-p "$REMOTE_PORT")
fi

remote() {
    # The local shell quotes each path with printf %q for the remote shell.
    # shellcheck disable=SC2029
    ssh "${ssh_options[@]}" "$remote_target" "$@"
}

printf -v remote_dir '%q' "$REMOTE_DIR"
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    ssh_options+=(-o BatchMode=yes -o StrictHostKeyChecking=yes)
    if ! remote "test -f $remote_dir/ctv_php/config.php && test -r $remote_dir/ctv_php/config.php"; then
        echo 'Cannot verify the existing server configuration. Check SSH and TARGET_DIR before deploying.' >&2
        exit 1
    fi
else
    remote "mkdir -p -- $remote_dir"
fi

printf 'Synchronizing ctv_php and ctv_web...\n'
rsync -az --human-readable \
    --exclude='deploy.sh' \
    --exclude='config.php' \
    --exclude='.htpasswd*' \
    --exclude='.setup-token' \
    --exclude='.setup.lock' \
    --exclude='var/' \
    -e "ssh ${ssh_options[*]}" \
    "$project_dir/ctv_php" "$project_dir/ctv_web" \
    "$remote_target:$REMOTE_DIR/"

if [[ ${GITHUB_ACTIONS:-} != true ]]; then
    answer=yes
    if remote "test -f $remote_dir/ctv_php/config.php"; then
        read -r -p 'A server configuration already exists. Update it with setup.php? [y/N] ' answer
    fi
    case "$answer" in
        y|Y|yes|YES)
            printf -v setup_command 'cd -- %q && exec %q ctv_php/setup.php' "$REMOTE_DIR" "$php_bin"
            printf -v quoted_setup_command '%q' "$setup_command"
            ssh -t "${ssh_options[@]}" "$remote_target" "bash -lc $quoted_setup_command"
            ;;
    esac
fi

printf 'Discovering cameras and indexing recordings (%s day(s))...\n' "$index_days"
printf -v index_command 'cd -- %q && %q ctv_php/bin/index.php --discover --days=%s' "$REMOTE_DIR" "$php_bin" "$index_days"
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    # Camera names and recording paths must stay out of public Actions logs.
    index_command+=" >/dev/null 2>&1"
fi
remote "$index_command"

printf 'Deployment complete.\n'
