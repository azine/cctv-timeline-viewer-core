# Deploy the PHP viewer

Keep this branch for production. Send application changes to `main` and
merge `main` into `deploy` when ready to publish. Keep deployment changes
on `deploy`. Use a merge commit so the workflow can verify the source.

## Production setup

In GitHub, open Settings → Environments → `prod`. Restrict deployments to
the `deploy` branch. Configure the existing installation as follows.

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `SSH_HOST` | Hostname |
| Variable | `SSH_USER` | SSH account |
| Variable | `TARGET_DIR` | Absolute directory containing `ctv_php` and `ctv_web` |
| Secret | `SSH_KEY` | Private deployment key |
| Secret | `KNOWN_HOSTS_ENTRY` | Verified SSH host key line for the target host and port |

The optional variables `SSH_PORT`, `PHP_BIN` and `INDEX_DAYS` default to
`22`, `php` and `1`. The server needs rsync, PHP CLI and a readable
`ctv_php/config.php`. Use the local script for first-time setup.

## Publish

Merge a pull request with base `deploy` and head `main`, or run the following
from a clean checkout.

```bash
git fetch origin
git switch deploy
git pull --ff-only origin deploy
git merge --no-ff origin/main
git push origin deploy
```

Each push updating `deploy` starts the PHP and frontend checks. After they
pass, the workflow verifies that the application matches the current
`main`, uploads both directories with rsync and runs discovery and indexing.
It preserves configuration, credentials and data. Only a successful run
sets `liveNow` and `release_YYYY-MM-DD_HHMM` (UTC) on the source commit
from `main`. Retry a failed run from Actions after correcting the cause.

## Local use

On `deploy`, keep the existing untracked `.env.prod.local` at the repository
root. It uses `REMOTE_HOST`, `REMOTE_USER` and `REMOTE_DIR`, with optional
`REMOTE_PORT`, `PHP_BIN` and `INDEX_DAYS`. Run `ctv_php/deploy.sh` to use
the interactive setup. A local run does not update GitHub tags.
