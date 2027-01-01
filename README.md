# hk-action

> [!WARNING]
> Pre-v1. Inputs, outputs and behavior may change incompatibly between
> releases, including under the floating `v0` tag. Pin a full commit SHA or an
> exact tag such as `v0.1.0`.

A GitHub Action that installs a pinned [hk](https://github.com/jdx/hk) release
and runs `hk check` on your repository. On hk releases that have
`--github-annotations`, each finding shows inline on the pull request and the
run gets a job summary of every step and finding.

```yaml
name: hk
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  hk:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: jdx/hk-action@v0
        with:
          version: 2.14.0
```

That installs hk 2.14.0 and runs `hk check --all` in the repository root. The
step fails when hk does.

## What it does

1. Downloads `version` from hk's GitHub releases for the runner's OS and
   architecture, checks the asset's SHA-256 against the digest GitHub records
   for the release, and verifies its build attestation with
   `gh attestation verify`, accepting only attestations signed by jdx/hk's
   release workflow.
2. With `mise: true`, runs [jdx/mise-action](https://github.com/jdx/mise-action)
   in `working-directory` first, which installs mise and the tools in your
   `mise.toml`, so the linters your hk steps call are on PATH.
3. Runs `hk <command>` with the file selection, extra arguments and report
   flags you chose, and `--github-annotations` when the installed hk has it.

## There is no default version

`version` is required. A new hk release can add rules and change builtins, so
it should reach CI in a commit that changes the version, not on whatever day
the release happens to be published. Use the same version your developers have
locally, for example the one pinned in `mise.toml`. Renovate and Dependabot can
bump it like any other pinned version.

If hk is already installed (say by mise-action, from your `mise.toml`), use
that one instead of downloading another:

```yaml
- uses: jdx/mise-action@v5
- uses: jdx/hk-action@v0
  with:
    install: false
```

With `install: false`, `version` is optional; if you set it, the hk on PATH
must report that version.

## Examples

### Check only the files a pull request changes

```yaml
- uses: actions/checkout@v7
- uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    files: changed
```

`files: changed` runs `hk check --from-ref <base> --to-ref HEAD`. On a pull
request the base is the pull request's base commit; on a push it is the commit
before the push. If the checkout lacks the base (the default depth-1 checkout
does), the action fetches that one commit. On a pull request this works with
the default checkout, because what is checked out is GitHub's merge commit,
whose diff against the base is exactly the pull request's changes. For other
setups, check out with `fetch-depth: 0` so hk can find the merge base.

When there is no base, as on the first push of a new branch or a manual run,
the action checks all files and says so in a notice.

Checking only changed files is faster but can miss problems a change causes in
files it did not touch. Many projects check changed files on pull requests and
all files on `main`:

```yaml
- uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    files: ${{ github.event_name == 'pull_request' && 'changed' || 'all' }}
```

### Install the project's tools with mise

```yaml
- uses: actions/checkout@v7
- uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    mise: true
```

### Run slow checks, in a subdirectory

```yaml
- uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    working-directory: services/api
    args: --slow --no-fail-fast
```

`args` is split on whitespace and appended to the command. Quotes are not
interpreted, so arguments cannot contain spaces.

### Upload SARIF to code scanning

```yaml
permissions:
  contents: read
  security-events: write
  actions: read # needed by upload-sarif in private repositories

steps:
  - uses: actions/checkout@v7
  - id: hk
    uses: jdx/hk-action@v0
    with:
      version: 2.14.0
      sarif: hk.sarif
  - if: ${{ !cancelled() && steps.hk.outputs.sarif != '' }}
    uses: github/codeql-action/upload-sarif@v4
    with:
      sarif_file: ${{ steps.hk.outputs.sarif }}
      category: hk
```

Only hk steps that set `diagnostic_format` produce SARIF findings. Code
scanning on a private repository needs GitHub Advanced Security; annotations
do not.

### Publish JUnit XML

```yaml
- id: hk
  uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    junit-xml: hk.junit.xml
- if: ${{ !cancelled() }}
  uses: actions/upload-artifact@v7
  with:
    name: hk-junit
    path: ${{ steps.hk.outputs.junit-xml }}
```

Each hk step becomes one test case.

### Report without failing

```yaml
- id: hk
  uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    fail-on-error: false
- run: echo "hk exited with $EXIT_CODE"
  env:
    EXIT_CODE: ${{ steps.hk.outputs.exit-code }}
```

### Run a hook instead of check

```yaml
- uses: jdx/hk-action@v0
  with:
    version: 2.14.0
    command: run pre-push
    files: changed
```

## Annotations

`github-annotations` decides whether hk writes annotations and a job summary,
through its `--github-annotations` flag:

| Value | hk has the flag | hk lacks the flag |
| --- | --- | --- |
| `auto` (default) | passed | not passed, with a warning |
| `true` | passed | the step fails |
| `false` | not passed | not passed |

Newer hk releases write annotations in GitHub Actions without the flag. With
`false`, the action passes `--no-github-annotations` to those, so nothing is
written.

With the flag, hk prints one annotation per finding (errors as errors,
warnings as warnings, notes as notices), each with its file, line and column,
so GitHub shows it on the pull request's changed lines. A step that fails
without findings gets one annotation holding its output. hk also appends a job
summary listing every step and every finding; GitHub shows at most 10 error and
10 warning annotations per step, and the summary is where the rest appear.

Findings come from hk steps that set `diagnostic_format`. See hk's
[diagnostics documentation](https://hk.jdx.dev/configuration#diagnostics).

## Inputs

| Input | Default | Description |
| --- | --- | --- |
| `version` | | hk release to install, such as `2.14.0`. Required unless `install` is false. |
| `install` | `true` | Download hk. When false, use the hk on PATH. |
| `verify-attestation` | `true` | Verify the download's build attestation with `gh attestation verify`. Needs the GitHub CLI, which GitHub-hosted runners have. The SHA-256 check happens either way. |
| `mise` | `false` | Run jdx/mise-action (`mise install`) in `working-directory` first. |
| `working-directory` | `.` | Directory to run hk in. |
| `command` | `check` | `check`, `fix`, or `run <hook>`. |
| `files` | `all` | `all` (`--all`), `changed` (`--from-ref <base> --to-ref HEAD`), or `none` (select files yourself in `args`). |
| `base` | pull request base, or the commit before a push | Commit or branch `files: changed` compares with. |
| `args` | | Extra hk arguments, split on whitespace. |
| `github-annotations` | `auto` | `auto`, `true` or `false`; see [Annotations](#annotations). |
| `sarif` | | Write SARIF to this path, relative to `working-directory`. |
| `junit-xml` | | Write JUnit XML to this path, relative to `working-directory`. |
| `fail-on-error` | `true` | Fail the step when hk exits non-zero. |
| `token` | `github.token` | Read-only token for the release API, attestation check, fetching `base`, and mise-action. |

## Outputs

| Output | Description |
| --- | --- |
| `version` | Version of the hk that ran. |
| `path` | Path of the hk binary. |
| `exit-code` | hk's exit status. |
| `github-annotations` | `true` if `--github-annotations` was passed. |
| `sarif` | Absolute path of the SARIF file, when `sarif` was set. |
| `junit-xml` | Absolute path of the JUnit XML file, when `junit-xml` was set. |

## Runners

Linux (x64 and arm64; the static musl build where there is no glibc), macOS on
Apple Silicon, and Windows (x64 and arm64). hk publishes no Intel macOS build.
Steps run with `bash`, which Windows runners provide through Git for Windows.

## Permissions

The action needs only `contents: read`. It writes nothing to the repository
and posts nothing; annotations and the job summary are workflow output, which
needs no extra permission.

## Development

`mise run lint` runs actionlint, shellcheck and zizmor, the same as CI. The
`test` workflow runs the action against a throwaway repository with one passing
and one failing hk step (`test/fixture.sh`) on Linux, macOS and Windows.

Releases run with [communique](https://communique.jdx.dev/guide/release-branches).
`start-release.yml` cuts `release/<version>` from the newest commit on `main`
that passed its checks, daily if a release is due or by hand. `release.yml`
tests that commit and publishes it once the maintainer has confirmed it, which
makes the tag `vX.Y.Z` and the GitHub release. Then it moves `vX`.

## License

MIT
