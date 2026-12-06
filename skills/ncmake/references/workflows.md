<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# CI workflows

## CI workflow manager

`make workflows-list` (alias `make workflows`) shows every workflow the configured sources offer, with source, status and description. Sources, in lookup order: `local`, the folder `ncmake-workflows/` of the app; `ncmake`, the templates of [ernolf/ncmake-workflows](https://github.com/ernolf/ncmake-workflows); `nextcloud`, the `nextcloud/.github` templates. On a name collision the first listed source wins, so an app's own workflow overrides a template of the same name. Discovery is live through the GitHub API, so new upstream workflows appear without an ncmake update.

The templates of ernolf/ncmake-workflows, all of them generic:

| File | What it does |
| --- | --- |
| `lint-actions.yml` | runs `make lint-actions`: actionlint, with shellcheck over the `run:` scripts, over every tracked workflow, with the self-hosted runners of Nextcloud as known labels when the repository has no actionlint configuration; a repository without workflows passes |
| `lint-actions-security.yml` | runs `make lint-actions-security`: zizmor offline over every tracked workflow and action definition; findings of medium and high severity fail, and `ZIZMOR_CODE_SCANNING=true` uploads them to code scanning |
| `lint-autoloader.yml` | runs `make php-audit`: fails on the `[!]` findings of `autoloader-*`, on `namespace-mismatch`, `psr-0` and `vendor-shadows-server` |
| `lint-containerfiles.yml` | hadolint, with shellcheck on every `RUN`, over every tracked Containerfile and Dockerfile; a repository without one passes |
| `lint-deps.yml` | runs `make deps-audit` on push, pull request and every day, the daily run on the default branch and every `stable*` branch with the lock of ncmake, each as a job of its own (`lint-deps (stable0.7)`): fails on a shipped dependency with a published vulnerability at the severity of the repository variable `LINT_DEPS_SEVERITY` (`critical`, `high`, `medium`, `low`, `info`) or above, `high` without it; an advisory without a severity fails at every threshold, and the job summary never shows the advisory text |
| `lint-info-xml-classes.yml` | runs `make php-audit`: fails on `info-xml-class-missing`, `info-xml-class-wrong-type`, `setup-check-wrong-type` and `repair-expensive-step` |
| `lint-licences.yml` | runs `make deps-audit NO_ADVISORIES=1`: fails on `licence-incompatible`, `licence-non-free` and `licence-missing` |
| `lint-markdown.yml` | markdownlint-cli2 over every tracked Markdown file, with the repository's configuration or a default without the rules GitHub Markdown breaks on purpose; a repository without Markdown passes |
| `lint-migrations.yml` | runs `make php-audit`: fails on the `[!]` findings of the `migration-*` rules, a migration the server stops the install or the update on |
| `lint-ocp.yml` | runs `make php-audit`: fails on `ocp-missing` and `ocp-since-above-min`; `ocp-removed-soon` and `ocp-deprecated` pass |
| `lint-openapi.yml` | runs `make php-audit`: fails on `openapi-drift`, compared with the committed `openapi*.json`, so the app needs neither psalm nor openapi-extractor |
| `lint-php-syntax.yml` | `php -l` over the tracked PHP files outside `vendor/`, `node_modules/` and a path with `{{`, without composer and without `appinfo/info.xml`; the version matrix comes from the `PHP_VERSIONS` variable, a `.php-version` file, in a Nextcloud app the PHP range of its servers as `make php-compat` derives it, or the template default; only an HTTP 404 counts as a missing page of that range, any other failure ends the job |
| `lint-routes.yml` | runs `make php-audit`: fails on `route-target-missing`, `route-duplicate` and `frontend-url-without-route`, and on `route-unreferenced` once the repository variable `LINT_ROUTES_UNREFERENCED` is `true` (only `true` or `false`; off by default, because a client outside the app calls routes the analyser cannot see) |
| `lint-secrets.yml` | runs `make secrets-audit SCOPE=history` over the commits of the push or the pull request, the whole history when the base is not reachable; fails on every `[!]` finding, and the log and the summary never show the secret |
| `lint-shell.yml` | `make lint-shell`: shellcheck and the rule `unset-local` over every tracked shell script, found by extension or by shebang, so extensionless commands are covered; a repository without shell scripts passes |
| `lint-version.yml` | runs `make lint-version`: fails when `package.json`, `composer.json` or `package-lock.json` states a version other than `appinfo/info.xml`; a repository without `appinfo/info.xml` passes |
| `lint-vue-imports.yml` | fails when a tracked source file imports the `@nextcloud/vue` root instead of a per-component entry point, which pulls the whole library into the module graph before tree shaking; a repository without a hit passes |
| `lint-web.yml` | ESLint, Stylelint and html-validate over the tracked JavaScript, CSS and HTML of a repository without a Node project, each at a pinned version; a configuration in the repository root wins over the tool's recommended set; a repository with a `package.json`, which lints through its own scripts, or without such files passes |
| `lint-yaml.yml` | yamllint over every tracked YAML file, with the repository's configuration or a default made for GitHub workflows; a repository without YAML passes |
| `backport.yml` | answers a `/backport to <branch>` comment on a pull request with a verified, signed-off pull request that carries its change to that branch; on an open pull request it runs at the merge (see below) |
| `deps-updater.yml` | runs `make deps-audit FIX=1` every day on the default branch and on every `stable*` branch with the lock of ncmake, since Dependabot opens security updates only from an alert and on the default branch only, and reaches the direct npm dependencies only; opens a pull request from `ncmake/deps/security-update-<branch>` through the GitHub App of the workflow updater when a lock file or `package.json` changed, naming each package with its locked and new versions, the holders lifted with it and the overrides written or removed, and the next run closes it once its base got the update another way; `@ncmake-updater rebase` rebuilds it |
| `github-changes.yml` | reads the GitHub changelog four times a day and opens an issue labelled `github-change` for an entry that retires something in Actions or, unless it is a release or an improvement, names an event, an action or a runner label of the workflows the repository maintains itself (the unmanaged files in `.github/workflows/`, `.ncmake/workflows/` and the templates next to a `properties.json`). When the title names an event with a `_` in its name, such as `pull_request_target`, or an action `owner/repo` that the entry also has in code or links, only that subject decides, for an entry that retires something too: the issue opens when a workflow uses it and lists it alone, and no issue opens when none does. A repository with managed copies only has nothing to watch, and the job ends without reading the changelog. One issue per entry, also across runs, with the link and what it names in which file, never the text of the entry |
| `branch-cleanup.yml` | deletes a merged pull request's head branch if it still exists, a workflow-shipped equivalent of the repository setting |
| `install-test.yml` | runs `make build` and `make install-test`: the staged app installed, enabled and used on the server images of the lowest and the highest declared major, with its PHPUnit suite against them; a `[!]` finding fails |
| `profile.yml` | on a pull request: builds the base it is merged into and the head with `make build`, packs the base with `make dist` and runs `make profile` with that tarball as `PREVIOUS`; fails on `request-broken-since` and `queries-added-since` and where the server does not measure the head, lists the requests with their status or with the added SQL and the frame of the app in the job summary and in a comment on the pull request, which a job of its own with `issues: write` and `pull-requests: write` makes and later updates, never for a fork; a base without `appinfo/info.xml`, or one that does not build or enable, leaves the comparison out with a note; only counts and status, never times |
| `release.yml` | builds the release tarball with ncmake and attaches it to the published GitHub release |
| `workflow-updater.yml` | refreshes the managed workflows on a schedule and opens a pull request when anything changed (see below) |

The gates on `deps-audit`, `php-audit` and `secrets-audit` fail on their own `[!]` findings only, list every place in the job summary, treat a missing report as a failed run and pass a repository without `appinfo/info.xml` (`lint-secrets` runs without it). Their thresholds are repository variables, not template properties, so they change without an updater pull request: `gh variable set LINT_DEPS_SEVERITY -b medium`. A `[!]` finding of `php-audit` that one of them fails on ends with a line naming the workflow, so the local report already shows which check will turn red.

Every call of the templates to GitHub with gh, git or curl runs through `lib/retry.sh` of ncmake on its terms, `RETRY_MAX` tries `RETRY_PAUSE` seconds apart; a job that makes one fetches the script into `$RUNNER_TEMP` first. That fetch and the fetch of the bootstrap come before the script and use curl's own retry on the same terms, 30 tries 10 seconds apart, whatever failed, a missing file too. A missing branch, file or label is asked with curl and `--missing-ok`, whose HTTP 404 is an answer, as gh fails the same way on a missing object and on a lost connection. The issue of `github-changes.yml` is created once per run, and the next run tries again; a comment or a reaction of the comment commands is tried again and may show twice when the answer of a try was lost. A template carries no retry loop and no `--retry` of its own.

A workflow of the app's own lives in `.ncmake/workflows/<name>.yml`, optionally with `<name>.properties.json` for its description, and is installed into `.github/workflows/` like any template. Dependabot keeps that folder current with `directory: "/.ncmake/workflows"`, which never touches `.github/workflows/`; `make workflows-update` then installs the change. Once such a workflow is generic, it belongs in ernolf/ncmake-workflows.

A further source is one line in `ncmake.mk`, `wf_sources += <owner>/<repo>[@<ref>][:<dir>]`, for a GitHub repository with the same layout (`dir` defaults to `workflows`, `ref` to the default branch); it ranks after `local` and before `ncmake` and `nextcloud`. For anything not GitHub-shaped, add a name instead and define `wf_src_<name>_list` (a GitHub contents API URL) and `wf_src_<name>_raw` (the prefix the files are downloaded from). The source `ncmake` reads `main`; `NCMAKE_WORKFLOWS_REF=<ref>` reads another branch or a tag. Each remote source costs one GitHub API call per run; `GITHUB_TOKEN` or `GH_TOKEN` raises the anonymous limit.

Status per file: `installed`, `update available`, `modified` (local edits, never overwritten), `missing` (in the lock but deleted locally), `unmanaged` (present but not installed through ncmake), `gone upstream`.

| Command | Effect |
| --- | --- |
| `make workflows-install W="lint-php,psalm-matrix"` | fetches the named workflows (the `.yml` suffix is optional, comma or space separated) |
| `make workflows-update` | brings every managed workflow to the current upstream state, skipping locally modified ones with a note; off the `stable*` branches it also installs the lint workflows the repository lacks whose make target finds a tracked file to check, as `make lint-applicable` prints them |

On install, GitHub's template placeholders are substituted (`$default-branch` from the origin HEAD; unknown ones are reported and left as they are) and the org-scoped runner labels of `data/github-runners.json` are rewritten to `ubuntu-latest` unless the origin owner is `wf_runner_org`, default `nextcloud`. Source, upstream sha and content hash go into `.github/workflows/.ncmake-workflows.json`, accompanied by a `.license` sidecar that keeps `make reuse` green without a `REUSE.toml` edit. Commit the lock and its sidecar together with the workflows.

Both targets take `COMMIT=1` and `PR=1`. They must run on `main` or a `stable*` branch. `COMMIT=1` opens the branch (`ncmake/ci/workflows-install` or `ncmake/ci/workflow-update`; on `stableX.Y` with the line appended, for example `ncmake/ci/workflows-install-stable0.7`), commits with `Signed-off-by` and one bullet per changed file, and prints the push command without pushing. `PR=1` implies `COMMIT=1` and additionally pushes and opens the pull request through `gh`, against the branch the target started from. Both refuse when the branch already exists locally or on origin, and discard the branch again when there was nothing to commit.

## Workflow updater and the comment commands

The shipped `workflow-updater.yml` keeps the managed workflows current on its own: a daily cron at 05:30 UTC plus `workflow_dispatch`. It runs `make dev-init` and `make workflows-update` and hands the result to `peter-evans/create-pull-request`, which commits through the API with `sign-commits` and `signoff`, so the commits are verified. Besides the default branch it refreshes every `stable*` branch that carries `.github/workflows/.ncmake-workflows.json`, each through a PR of its own against the line from `ncmake/ci/workflow-update-<branch>`; only the workflows the line already has are refreshed. Authentication is a GitHub App, through the repository secrets `NCMAKE_UPDATER_CLIENT_ID` and `NCMAKE_UPDATER_PRIVATE_KEY` (setup: <https://github.com/ernolf/ncmake/wiki/GitHub-App>). Once one of its pull requests is merged, a cleanup job deletes its branch.

**The rebase comment command.** When a pull request of the updater has fallen behind its base, comment on it:

```text
@ncmake-updater rebase
```

The workflow re-runs the update against the current base of that pull request, the default branch or the line, so `create-pull-request` rebuilds the branch from scratch. It reacts with 👀 when it picks the comment up and with 🚀 when it is finished, both through the default `github.token` with `issues: write` and `pull-requests: write`; a reaction on a comment of a pull request needs the latter.

Two things about it are worth knowing:

* The trigger is gated. Only a comment on a **pull request of the updater**, whose author association is `OWNER`, `MEMBER` or `COLLABORATOR`, starts the job. A comment on an issue or on any other pull request, or from anyone else, does nothing, so another workflow that opens pull requests through the same app can answer the command on its own pull request, as `backport.yml` does.
* Use it instead of GitHub's "Update with rebase" button. That button, like a `git rebase` in the runner, pushes commits that carry no signature, so the pull request loses its verified status. Going through the API keeps every commit verified.

**The backport comment command.** The template `backport.yml` (`make workflows-install W=backport`, same GitHub App and secrets) carries a merged change to a maintenance line. Comment on the pull request, one line per target branch:

```text
/backport to stable0.7
```

* On a merged pull request it runs at once; on an open one it waits for the merge, which reads all comments again, the newest per branch counting. The author association gate is the same as for the rebase command.
* It cherry-picks the pull request's own non-merge commits from `refs/pull/<n>/head` with `--no-commit` onto the target branch and commits the result through `create-pull-request` as one verified, signed-off commit on `ncmake/backport/<n>/<branch>`, with the original messages and their `(cherry picked from commit …)` lines. The title is the original one with `[<branch>]` appended.
* Reactions on the command: 👀 picked up, 🚀 pull request open, 👎 failed (a comment names the conflicting files or the missing branch and gives the manual commands), 😕 not understood.
* The merge trigger is the `push` of the merge commit to the default branch or a `stable*` branch, never `pull_request_target`, which GitHub blocks by default since December 2026. The job finds the merged pull request by its `merge_commit_sha` and runs the workflow copy of the branch it was merged into, with secrets, also for a fork. A command that waits on a pull request against `stableX.Y` therefore needs the workflow on that branch too; otherwise write it after the merge. A new branch, a force push and a deleted branch start no backport.
* `@ncmake-updater rebase` on an open backport pull request (`ncmake/backport/<n>/<branch>` of the repository, against that branch) runs the backport of `#<n>` again on the current line, as a new `/backport to` on the original would: `create-pull-request` rebuilds the branch, so the pull request keeps one verified, signed-off commit and its checks run again. Same author association gate; reactions and answers go to the backport pull request, and for a conflict the manual commands end in a force push. Recommend it over GitHub's "Update branch" button, which adds a merge commit.
