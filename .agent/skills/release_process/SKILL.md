---
name: Release Process
description: Guide to Docklift's manual release flow (root VERSION file, sync-version.sh, Release workflow).
---

# Release Process

The root `VERSION` file (`X.Y.Z`, one line) is the single source of the product version. A release
is a manual run of the **Release** workflow: it checks that CI and Install passed for the commit,
bumps `VERSION` (or releases it as it is), syncs the copies, writes the `CHANGELOG.md` section,
builds the image for linux/amd64 + linux/arm64, commits, tags `vX.Y.Z`, pushes
`ghcr.io/ssujitx/docklift:X.Y.Z` (+ `latest`), publishes the GitHub Release "Docklift vX.Y.Z" with
`install.sh`, `upgrade.sh` and `uninstall.sh` attached, and deploys the docs site.

## How It Works

```
Push to master → CI + Install green → Actions → "Release" (bump, dry_run)
  release: CI gate → bump → notes → image build (2 platforms) → commit + tag + push
  image:   push ghcr.io/ssujitx/docklift:X.Y.Z + latest, check it   (packages: write, this job only)
  publish: GitHub Release + install.sh / upgrade.sh / uninstall.sh assets
  docs:    Pages
```

### Pipeline Steps
1. **CI** (`ci.yml`) and **Install** (`install.yml`) run on push; Release does not re-test.
2. Run **Release** from master with `bump` = `patch` | `minor` | `major` | `current`, optionally
   `dry_run`, and (emergencies only, default off) `skip_ci_check`.
3. **Require green CI and Install** (`scripts/release-ci-gate.sh HEAD ci.yml install.yml`, needs
   `actions: read`): for each workflow, a `push` or `workflow_dispatch` run on master for the exact
   HEAD commit must have `conclusion: success` (any successful run of that commit counts;
   `pull_request` runs do not). It fails, naming the workflow and the run URL, when the run failed,
   is still running, or does not exist. **paths-ignore**: a push that only touches a workflow's
   ignored paths (`website/**`, `docs.yml`, and for CI `install.yml`) has no run. Then the gate walks
   back along first-parent history to the nearest commit that has a run, and accepts it only if it
   succeeded and every file changed since then is in that workflow's `on.push.paths-ignore` (read
   from the workflow file); release commits (`chore(release): vX.Y.Z`, `[skip ci]`) are left out of
   that diff. Anything else without a run (a `[skip ci]` commit of code, a cancelled run) blocks: run
   CI / Install on master by hand (both have `workflow_dispatch`).
4. **Bump VERSION**: `patch` 3.0.0 → 3.0.1, `minor` → 3.1.0, `major` → 4.0.0. `current` keeps `VERSION`
   as it is (for a `VERSION` you already changed in a commit).
5. **Reject duplicate tag**: fails if `vX.Y.Z` exists locally or on origin. With `current` this means
   "VERSION is already released": bump it, or commit a new `VERSION` first.
6. **Sync version copies**: `scripts/sync-version.sh` (see below).
7. **Build release notes and CHANGELOG**: `scripts/release-notes.sh vX.Y.Z NOTES_FILE` groups every
   non-merge commit since the previous `v*` tag (oldest first, earlier `chore(release):` commits left
   out) as `- subject ([sha](commit link))`. It writes the GitHub Release body (`## What's Changed`
   + **Full Changelog** compare link) and adds `## [X.Y.Z](compare link) (YYYY-MM-DD)` with the same
   list at the top of `CHANGELOG.md`. It fails when there is no commit since the previous tag.
8. **Show release diff**: `git status` + `git diff`.
9. **Build image** (also on `dry_run`, never pushed here): `docker/build-push-action` for
   `linux/amd64,linux/arm64` from the working tree (what the release commit holds), `VERSION` build
   arg, layers to the GitHub Actions cache (`scope=docklift-release`). The web and Go stages run on
   the runner's platform and cross-compile; QEMU runs only the arm64 runtime stage (`apk add`,
   `railpack --version`). Everything up to here is the dry-run preview.
10. **Commit, tag, and push** (skipped on `dry_run`): `chore(release): vX.Y.Z` with `[skip ci]` in the
   body, annotated tag `vX.Y.Z`, one `git push --atomic` of master and the tag (if master moved since
   the run started, nothing lands).
11. **Push image** (job `image`, skipped on `dry_run`; the only job with `packages: write`): checks
    out the tag, rebuilds from the cache and pushes `ghcr.io/ssujitx/docklift:X.Y.Z` and `:latest`
    with OCI labels (`org.opencontainers.image.source` links the package to the repo, `.version` is
    what install/upgrade check) and `index:` annotations; then checks both platforms are in the
    index and that the amd64 image's `/api/health` reports X.Y.Z. It runs before the GitHub Release,
    so the image exists once the release is "latest".
12. **Create GitHub Release** (job `publish`, skipped on `dry_run`): `gh release create vX.Y.Z --title
    "Docklift vX.Y.Z" --verify-tag --latest install.sh upgrade.sh uninstall.sh` (the scripts of the
    tagged commit), so `https://github.com/SSujitX/docklift/releases/latest/download/<script>` is the
    script shipped with the latest release.
13. **Docs** (skipped on `dry_run`): `docs.yml` via `workflow_call` with `ref: vX.Y.Z`, so docklift.dev
    builds from the release commit (new changelog). Docs also runs alone on `website/**` /
    `CHANGELOG.md` pushes.

The homepage preview and `/changelog` read the root `CHANGELOG.md` at VitePress build time
(`website/scripts/sync-changelog.mjs`, `website/.vitepress/changelog.data.ts`, which splits releases on
`## [x.y.z]` and the `# [x.y.0]` headings semantic-release wrote up to 3.0.0). Do not edit released
sections by hand; fix wording in a later commit if needed.

## Key Files

| File | Purpose |
|------|---------|
| `VERSION` | **Version source of truth** |
| `scripts/sync-version.sh` | `sync` (default) writes `VERSION` into every copy; `check` fails on drift (CI runs it) |
| `scripts/release-notes.sh` | Release notes + `CHANGELOG.md` section from the git log since the previous tag, grouped by commit type (`scripts/release-notes.awk`) |
| `.github/workflows/release.yml` | Manual **Release** (`bump`, `dry_run`, `skip_ci_check`): gate, image, GitHub Release, Docs |
| `scripts/release-ci-gate.sh` | The CI / Install gate (see step 3) |
| `.github/workflows/install.yml` | Install smoke matrix (`fresh`, `from-release`; the `fresh` cell also runs `tests/e2e`) |
| `.github/workflows/ci.yml` | Go, contract suite, frontend, shell checks (incl. `sync-version.sh check`), image build + smoke test |
| `.github/workflows/docs.yml` | VitePress → GitHub Pages (`workflow_call` input `ref`) |
| `CHANGELOG.md` | One section per release, newest first |
| `package.json` (root) | Not a Node package: only a synced `version` copy, kept for existing installs (below) |

## Where the version is read

| Consumer | How it gets the version |
|----------|-------------------------|
| Go binary (`docklift/internal/version.Version`, `/api/health`, `/api/system/version`) | `-ldflags -X`: the `Dockerfile` reads `/src/VERSION` unless `--build-arg VERSION` is given (`DOCKLIFT_BUILD_VERSION` in compose); `make build` / `make server` / `make dev` read `VERSION` |
| Dashboard label (`__APP_VERSION__`) | `frontend/vite.config.ts` reads `../VERSION`, or `DOCKLIFT_APP_VERSION` (the Dockerfile sets it from the `VERSION` build arg) |
| `install.sh`, `install-dev.sh`, `upgrade.sh` | `$INSTALL_DIR/VERSION`; `install.sh` / `upgrade.sh` fall back to the root `package.json` for checkouts of 3.0.0 and older |
| `frontend/package.json` `version` | Copy, synced |
| Root `package.json` `version` | Copy, synced (see below) |
| Release-pin examples (`v=X.Y.Z`, `DOCKLIFT_VERSION=X.Y.Z`, `--build-arg VERSION=X.Y.Z`) in `README.md`, `commands.md`, `website/guide/commands.md`, `website/guide/installation.md`, `install.sh`, `upgrade.sh`, `Dockerfile` | Copies, synced. Every such example in those files is rewritten; name an older release another way ("tag v2.1.6") |

The Go module has no version of its own. `uninstall.sh` reads no version.

### Why the root `package.json` stays

The `upgrade.sh` shipped with 3.0.0 is on disk at `/opt/docklift/upgrade.sh` on existing installs, and
the dashboard's **Upgrade** button runs that copy (`server/internal/api/system/host_linux.go`). After it
checks out the new tag it reports the new version from the root `package.json`. Keeping a minimal
`package.json` with the synced `version` lets those installs print `3.0.0 → X.Y.Z` instead of
`unknown`. (2.1.x installs read `backend/package.json`, which 3.0.0 already removed.) The file can go
once no supported install runs a pre-VERSION `upgrade.sh`.

## How to Release

```bash
# 1. Commit (conventional messages: they become the changelog lines) and push to master
git commit -m "fix(deploy): description of change"
git push origin master

# 2. Wait for CI + Install (Release refuses otherwise), then GitHub → Actions → "Release" → Run workflow
#    bump: patch | minor | major | current, dry_run: true first to preview the diff, notes and image build
# 3. Run again with dry_run off
```

Local checks:

```bash
./scripts/sync-version.sh check    # what CI runs
./scripts/sync-version.sh          # after changing VERSION by hand (then commit; release with bump=current)
```

| `bump` | `VERSION` 3.0.0 → | Tag |
|--------|-------------------|-----|
| `patch` | 3.0.1 | `v3.0.1` |
| `minor` | 3.1.0 | `v3.1.0` |
| `major` | 4.0.0 | `v4.0.0` |
| `current` | 3.0.0 (unchanged) | `v3.0.0`: fails, it exists |

## What install and upgrade expect

`install.sh` and `upgrade.sh` resolve the target through `GET /repos/SSujitX/docklift/releases/latest`
(`tag_name`), check the tag with `git ls-remote`, then `git checkout` it; the server's version check
(`/api/system/version`) strips the `v` from the same `tag_name`. Release tags must stay `vX.Y.Z`
on master, and the GitHub Release must be the latest (non-draft, non-prerelease; `--latest`).
The release title ("Docklift vX.Y.Z") is not read by anything. For a `vX.Y.Z` target they pull
`ghcr.io/ssujitx/docklift:X.Y.Z` and fall back to a source build (see `build_pipeline`, "Prebuilt
release image"); the image tag is the tag without the `v`.

Documented commands use the release assets:
`curl -fsSL https://github.com/SSujitX/docklift/releases/latest/download/install.sh | sudo bash` (same
for `upgrade.sh`, `uninstall.sh`). Releases before the asset upload have no assets, so those URLs
404 until the first release made by this workflow (or until the scripts are uploaded to the
current latest release by hand). The `raw.githubusercontent.com/SSujitX/docklift/master/...` URLs
must keep working: the scripts stay at the repo root. `install-dev.sh` is only published there.

The GHCR package `docklift` is created private on the first push. Make it public once (GitHub →
profile → **Packages** → `docklift` → **Package settings** → **Danger Zone → Change visibility** →
**Public**); until then anonymous pulls are denied and every install builds from source.

## Server upgrade script (`upgrade.sh`)

When documenting or changing upgrades:
- Pin `ROLLBACK_REF=$(git rev-parse HEAD)` before fetching new code.
- On compose build failure **or** failed `/api/health` after start: checkout previous ref, restore
  `.db.bak`, recreate stack. A pulled release image is tagged `docklift-backend` only after
  `tag_running_images`, so the same rollback applies.
- Stop backend before DB snapshot; prefer `sqlite3 .backup`, else copy while stopped.
- Tag `docklift-backend:pre-upgrade` before rebuild (the script also tags a leftover
  `docklift-frontend` from a 2.x install); rollback retags those images (do not rely only on
  rebuilding an old git ref).
- Upgrading from 2.x removes the obsolete `docklift-frontend` and `docklift-nginx` containers
  (`OBSOLETE_CONTAINERS` / `remove_obsolete_containers`); the stack is then `backend`, `nginx-proxy`,
  `certbot`. The new backend applies the embedded SQL migrations on start, over the existing database.
- Create/validate backup directory **before** stopping backend.
- `docker compose stop backend` must succeed; probe run-state as running | stopped | probe-error
  (no `|| true` on stop). Abort before DB copy on running **or** probe-error; restart backend on abort.
- Capture `backend_run_state` with `if backend_run_state; then … else BACKEND_STATE=$?; fi` —
  never as a standalone call under `set -e` (return 1/2 would abort before the snapshot).
  Behavioral coverage: `scripts/test-upgrade-backend-run-state.sh` (stubbed Docker).
- `arm_rollback` immediately after verified stop; `disarm_rollback` only after final health OK.

- Health probe (`health_ok`): `docker exec docklift-backend wget -q -O /dev/null http://127.0.0.1:8000/api/health`
  (the Go image has busybox `wget`; the `node` fetch fallback only matters when rolling back to a 2.1.x image).
- Print `http://SERVER_IP:8080` after success.
- Preserve `data/`, `deployments/`, nginx confs, certs, user `dl_*` containers.
- `format_time` must tolerate `((0))` under `set -e` (`|| true`).

Install scripts (`install.sh` / `install-dev.sh`): print Dashboard URL + Setup code; `cd /opt/docklift`
before `docker compose`; same `format_time` rule. `install.sh` accepts optional release pin
(`bash -s -- v=X.Y.Z` / `DOCKLIFT_VERSION`); default is GitHub `releases/latest`. Validates the
tag (ls-remote) before `compose down`; fails closed if latest cannot be resolved (no master fallback).

Uninstall: DockLift-named/labelled resources only (incl. `dl-net-*`); **no** host-wide
`docker system prune` / `builder prune`.

## GitHub Token

Checkout (and so the release push) uses `secrets.GH_TOKEN || github.token`. Set `GH_TOKEN` to a
Personal Access Token with `repo` scope when master is branch-protected; otherwise the workflow's
`GITHUB_TOKEN` (`contents: write`) is enough. `gh release create` uses `github.token`. A push made with
the PAT would start CI / Install / Docs on the release commit; `[skip ci]` in the commit body stops that
(Docs runs from Release instead). Pushes made with `GITHUB_TOKEN` start no workflows anyway.

## Troubleshooting

| Issue | Fix |
|-------|-----|
| CI: "X is out of sync with VERSION" | Run `./scripts/sync-version.sh` and commit |
| Release: "Tag vX.Y.Z already exists" | `current` on a released VERSION, or a tag made by hand: pick a bump, or delete the stray tag |
| Release: "No commits since vX.Y.Z" | Nothing to release; commit something first |
| Release: push rejected | master moved during the run (`--atomic`, nothing landed): run Release again; or the token cannot push to a protected master (set `GH_TOKEN`) |
| "Release runs from master only" | Pick master in "Use workflow from" |
| Release: "Release blocked: … CI / Install …" | The gate (step 3): wait for the run, fix it, or run the workflow on master by hand. `skip_ci_check` only for emergencies |
| Release: image or publish job failed after the tag was pushed | "Re-run failed jobs" on the same run (outputs of the release job are kept); a new run would bump past the tag |
| Installs print "No prebuilt image … denied" | The GHCR package is private: make it public (above) |
| Release shipped something broken | Release does not re-test; the gate only checks that CI and Install passed |
| Binary reports the wrong version | Check `VERSION` and that the image build got no stale `VERSION` build arg (`DOCKLIFT_BUILD_VERSION` in compose) |
| Site shows no new changelog section | Docs must build the tag (`ref` input); re-run Docs with `workflow_dispatch` on master |

semantic-release (`release.config.cjs`, the root devDependencies) is gone; do not add it back, and do
not bump versions with `npm version` / `bumpp`. Change `VERSION` (or let Release do it) and run
`sync-version.sh`.
