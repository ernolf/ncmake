# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake developer module: CI workflow manager.
#
# Installs GitHub Actions workflows into .github/workflows/ from their upstream
# sources and keeps them updatable. Discovery is dynamic (the sources are listed
# via the GitHub contents API), so new upstream workflows appear here without a
# module update. Provenance lives in .github/workflows/.ncmake-workflows.json
# (committed with the workflows): per file the source, the upstream blob sha and
# the hash of the installed content - that is what makes the three states
# distinguishable: up to date, update available, locally modified.

# Sources, in lookup order: on a name collision the first listed source wins,
# so a workflow of the app's own folder overrides a template of the same name,
# and a template of ernolf/ncmake-workflows one of nextcloud/.github. A source
# added in ncmake.mk (wf_sources += <source>) ranks between the app's folder and
# the two built-in sources. ncmake.mk is read before this module, so the list is
# assembled here instead of defaulted: a += there would otherwise replace it.
#
# A source is either the shorthand owner/repo[@ref][:dir] of a GitHub repository
# (dir defaults to workflows, ref to the default branch) or a name with a _list
# (GitHub contents API) and a _raw (download) URL, defined as wf_src_<name>_list
# and wf_src_<name>_raw - the form for anything that is not GitHub-shaped.
wf_sources := local $(filter-out local ncmake nextcloud,$(wf_sources)) ncmake nextcloud
export wf_sources

# The app's own workflows: the folder wf_local_dir of the checkout, the source
# local. Dependabot keeps it current with directory: "/.ncmake/workflows", which
# never reaches .github/workflows, and workflows-update installs the change.
wf_local_dir ?= .ncmake/workflows
export wf_local_dir

# The templates release on their own, so the source ncmake does not follow
# NCMAKE_REF: it reads main of ernolf/ncmake-workflows, and NCMAKE_WORKFLOWS_REF
# names another branch or a tag. The name ncmake stays, so the lock entries of
# the apps keep resolving.
wf_ref = $(or $(NCMAKE_WORKFLOWS_REF),main)
export wf_src_ncmake_list    = https://api.github.com/repos/ernolf/ncmake-workflows/contents/workflows?ref=$(wf_ref)
export wf_src_ncmake_raw     = https://raw.githubusercontent.com/ernolf/ncmake-workflows/$(wf_ref)/workflows
export wf_src_nextcloud_list = https://api.github.com/repos/nextcloud/.github/contents/workflow-templates
export wf_src_nextcloud_raw  = https://raw.githubusercontent.com/nextcloud/.github/master/workflow-templates

wf_dir  = .github/workflows

# The Nextcloud templates target the org's own runner pool: its labels are
# org-scoped and do not exist in a repo outside that org, so those jobs would
# queue forever. On install each old=new pair is applied to the fetched file, so
# the templates run anywhere. The labels are data of ncmake,
# data/github-runners.json, and each is rewritten to ubuntu-latest, the runner
# GitHub hosts for every repository.
#
# Whether to rewrite is decided from the origin owner (gh_slug): a repo INSIDE
# wf_runner_org keeps the labels (it really has those runners), every other repo
# gets the rewrite - so both cases need no configuration. Override either in
# ncmake.mk: set wf_runner_org to your org, or set wf_runner_rewrite directly
# (empty = never rewrite, or your own space-separated old=new pairs).
wf_runner_org     ?= nextcloud
wf_runner_rewrite ?= $(if $(filter $(wf_runner_org),$(firstword $(subst /, ,$(gh_slug)))),,$(foreach l,$(call ncmake_data,github-runners,self_hosted),$(l)=ubuntu-latest))

# The Nextcloud templates compute the versions they test against with the action
# nextcloud-libraries/nextcloud-version-matrix, whose table is maintained by
# hand. The action version-matrix of ernolf/ncmake-workflows has the same inputs
# and outputs and reads the data ncmake generates every day. With 1 the manager
# puts it in place of the original in every workflow it installs, with 0 the
# original stays. Unlike the runner labels, both actions work in every
# repository, so this is a choice: the nextcloud org keeps its own action by
# default, every other owner gets the one of ncmake. Set it in ncmake.mk to
# decide otherwise; workflows-update converts the installed files either way.
wf_own_matrix ?= $(if $(filter nextcloud,$(firstword $(subst /, ,$(gh_slug)))),0,1)
export wf_own_matrix
# The newest commit that changed the action: the pin moves with the action, not
# with every commit of the repository.
export wf_matrix_commits = https://api.github.com/repos/ernolf/ncmake-workflows/commits?path=version-matrix&sha=$(wf_ref)&per_page=1
export wf_matrix_ref = $(wf_ref)

# REUSE for the generated lock file: JSON carries no comment, so a .license
# sidecar declares it (the REUSE sidecar convention). It is generated content, so
# CC0-1.0 is the natural default - the same license the Nextcloud apps put on
# their generated files. Override in ncmake.mk to match your app's convention.
wf_lock_license   ?= CC0-1.0
# Copyright holder for the sidecar. The year is read from date at generation
# time, so a file regenerated in a later year carries that year on its own -
# right for generated content. Override the whole line in ncmake.mk.
wf_lock_copyright ?= $(shell date +%Y) [ernolf] Raphael Gradenwitz
export wf_lock_license
export wf_lock_copyright

# The tool itself: plain python3 (a core requirement anyway), written to the
# build cache at run time - the same pattern the changelog target uses for its
# cliff config, so no quoting acrobatics in the recipes.
define wf_tool
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile

WF_DIR = '.github/workflows'
LOCK = os.path.join(WF_DIR, '.ncmake-workflows.json')
SOURCES = os.environ.get('wf_sources', '').split()
SHORTHAND = re.compile(r'^([\w.-]+)/([\w.-]+)(?:@([^:]+))?(?::(.+))?$$')

def fetch(url):
    headers = ['User-Agent: ncmake']
    # Anonymous, the contents API allows 60 requests per hour and source IP, which
    # a hosted runner shares with every other job on it; a token, where the
    # environment offers one, raises that to 5000, as for make dev-init.
    tok = os.environ.get('GITHUB_TOKEN') or os.environ.get('GH_TOKEN')
    if tok and url.startswith('https://api.github.com/'):
        headers.append('Authorization: Bearer ' + tok)
    # Through the retry of the core. The headers go to curl in a file only this
    # user can read, so the token does not show in the process list.
    retry = os.environ.get('ncmake_retry_sh', '')
    fd, hdr = tempfile.mkstemp()
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            f.write(''.join(h + '\n' for h in headers))
        run = subprocess.run((['sh', retry] if retry else []) + ['curl', '-fsSL', '--connect-timeout', '30', '--speed-time', '30', '--speed-limit', '1', '-H', '@' + hdr, url], stdout=subprocess.PIPE)
    finally:
        os.unlink(hdr)
    if run.returncode != 0:
        raise RuntimeError('curl %s failed (exit %d)' % (url, run.returncode))
    return run.stdout

def urls(src):
    m = SHORTHAND.match(src)
    if not m:
        return os.environ['wf_src_%s_list' % src], os.environ['wf_src_%s_raw' % src]
    owner, repo, ref, path = m.groups()
    path = (path or 'workflows').strip('/')
    lst = 'https://api.github.com/repos/%s/%s/contents/%s' % (owner, repo, path)
    if ref:
        lst += '?ref=' + ref
    # raw resolves HEAD to the default branch, as the listing without a ref does.
    return lst, 'https://raw.githubusercontent.com/%s/%s/%s/%s' % (owner, repo, ref or 'HEAD', path)

def entries(src):
    if src != 'local':
        lst, raw = urls(src)
        return [(e['name'], e['sha'], raw + '/' + e['name']) for e in json.loads(fetch(lst))]
    # The app's own folder, listed as the API lists a remote one: the git blob sha
    # stands in for the upstream sha, so an edit there shows as an update.
    d = os.environ.get('wf_local_dir', '')
    out = []
    if d and os.path.isdir(d):
        for n in sorted(os.listdir(d)):
            p = os.path.abspath(os.path.join(d, n))
            if os.path.isfile(p):
                with open(p, 'rb') as f:
                    data = f.read()
                sha = hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()
                out.append((n, sha, pathlib.Path(p).as_uri()))
    return out

def listing(src):
    out = {}
    props = {}
    for n, sha, url in entries(src):
        if n.endswith('.properties.json'):
            props[n] = url
        elif n.endswith(('.yml', '.yaml')):
            out[n] = {'sha': sha, 'raw': url, 'src': src, 'props': None}
    for n, e in out.items():
        e['props'] = props.get(re.sub(r'\.ya?ml$$', '', n) + '.properties.json')
    return out

def catalog():
    merged = {}
    for src in SOURCES:
        try:
            for n, e in listing(src).items():
                merged.setdefault(n, e)
        except Exception as exc:
            print('WARNING: source %s unavailable (%s)' % (src, exc), file=sys.stderr)
    return merged

def description(entry):
    if not entry['props']:
        return ''
    try:
        desc = json.loads(fetch(entry['props'])).get('description', '')
        # Some upstream descriptions span lines; the table needs one.
        return ' '.join(desc.split())
    except Exception:
        return ''

def load_lock():
    try:
        with open(LOCK, encoding='utf-8') as f:
            return json.load(f)
    except FileNotFoundError:
        return {}

def save_lock(lock):
    os.makedirs(WF_DIR, exist_ok=True)
    with open(LOCK, 'w', encoding='utf-8') as f:
        json.dump(lock, f, indent=2, sort_keys=True)
        f.write('\n')
    # JSON carries no SPDX header, so declare the generated lock via a .license
    # sidecar - keeps make reuse green without touching the app's REUSE.toml.
    lic = os.environ.get('wf_lock_license', 'CC0-1.0')
    cop = os.environ.get('wf_lock_copyright', '').strip()
    # REUSE-IgnoreStart
    with open(LOCK + '.license', 'w', encoding='utf-8', newline='\n') as f:
        if cop:
            f.write('SPDX-FileCopyrightText: %s\n' % cop)
        f.write('SPDX-License-Identifier: %s\n' % lic)
    # REUSE-IgnoreEnd

# A file the manager writes can carry a license the repository has no text for,
# and make reuse then fails. The text comes from the SPDX license list, where
# reuse download gets it too. A repository that does not follow REUSE (neither
# LICENSES/ nor REUSE.toml) gets no LICENSES/ folder of its own.
SPDX_TEXT = 'https://raw.githubusercontent.com/spdx/license-list-data/main/text/%s.txt'

def add_licenses(paths):
    if not (os.path.isdir('LICENSES') or os.path.isfile('REUSE.toml')):
        return []
    # REUSE-IgnoreStart
    tag = re.compile(r'SPDX-License-Identifier:\s*(.+)')
    # REUSE-IgnoreEnd
    need = {}
    for path in paths:
        with open(path, encoding='utf-8') as f:
            for line in f:
                m = tag.search(line)
                if not m:
                    continue
                for lic in re.findall(r'[A-Za-z0-9][A-Za-z0-9.+-]*', m.group(1)):
                    if lic not in ('AND', 'OR', 'WITH'):
                        need.setdefault(lic, path)
    added = []
    for lic, path in sorted(need.items()):
        target = os.path.join('LICENSES', lic + '.txt')
        if os.path.exists(target):
            continue
        if lic.startswith('LicenseRef-'):
            sys.exit('ERROR: %s is under %s, which is not on the SPDX license list - add %s yourself.' % (path, lic, target))
        try:
            text = fetch(SPDX_TEXT % lic)
        except Exception as e:
            sys.exit('ERROR: could not fetch the license text of %s for %s: %s' % (lic, path, e))
        os.makedirs('LICENSES', exist_ok=True)
        with open(target, 'wb') as f:
            f.write(text)
        print('added: %s (license of %s)' % (target, path))
        added.append(target)
    return added

def file_hash(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()

def default_branch():
    try:
        ref = subprocess.run(
            ['git', 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD'],
            capture_output=True, text=True, encoding='utf-8',
        ).stdout.strip()
        if ref:
            return ref.split('/', 1)[1]
    except Exception:
        pass
    return 'main'

# The placeholders of GitHub's workflow templates, as the README of
# actions/starter-workflows lists them. Only these are matched: a shell variable
# followed by a hyphen in a run: block ($tag-php$minor) has the same shape.
PLACEHOLDER = re.compile(r'\$$(?:default-branch|protected-branches|cron-daily)(?![A-Za-z0-9_-])')

def substitute(text, name):
    for token in sorted(set(PLACEHOLDER.findall(text))):
        if token == '$$default-branch':
            branch = default_branch()
            text = text.replace(token, branch)
            print('  %s: replaced %s with %s' % (name, token, branch))
        else:
            print('  WARNING %s: placeholder %s left as-is - edit the file manually' % (name, token))
    return text

def rewrite_runners(text, name):
    # Longest-match first so a replacement value that is a prefix of a rewritten
    # label (ubuntu-latest vs ubuntu-latest-low) never gets rewritten in turn.
    for pair in sorted(os.environ.get('wf_runner_rewrite', '').split(), key=len, reverse=True):
        if '=' in pair:
            old, new = pair.split('=', 1)
            if old in text:
                text = text.replace(old, new)
                print('  %s: runner %s -> %s' % (name, old, new))
    return text

# Template defects that break an app outside the Nextcloud org, fixed on
# install until upstream fixes the template: per template, old=new pairs.
# psalm: the template appends --threads=1 to "composer run psalm", whose app
# script often sets --threads itself; psalm 7.5 and later abort on the repeated
# option (vimeo/psalm#13680). ncmake#515. An install that no longer finds the old
# text warns; the entry is then obsolete and goes.
PSALM_THREADS = ('composer run psalm -- --threads=1 --monochrome', 'composer run psalm -- --monochrome')
TEMPLATE_FIXES = {
    'psalm.yml': [PSALM_THREADS],
    'psalm-matrix.yml': [PSALM_THREADS],
}

def fix_template(text, name):
    for old, new in TEMPLATE_FIXES.get(name, []):
        if old in text:
            text = text.replace(old, new)
            print('  %s: fixed %s -> %s' % (name, old, new))
        else:
            print('  WARNING %s: the template no longer has %s - the fix of ncmake is obsolete' % (name, old))
    return text

# An installed workflow that still has the old text of a fix is out of date even
# when its template is not, so workflows-update brings the fix to it.
def needs_fix(name):
    try:
        with open(os.path.join(WF_DIR, name), encoding='utf-8') as f:
            text = f.read()
    except OSError:
        return False
    return any(old in text for old, _ in TEMPLATE_FIXES.get(name, []))

# The uses: line of the original action with its version comment.
MATRIX_USES = re.compile(r'^(\s*(?:-\s+)?uses:\s*)nextcloud-libraries/nextcloud-version-matrix@\S+(?:[ \t]+#[^\n]*)?$$', re.M)
OWN_MATRIX = os.environ.get('wf_own_matrix', '').strip()
if OWN_MATRIX not in ('0', '1'):
    sys.exit('ERROR: wf_own_matrix is "%s", it takes 1 (the version matrix of ncmake) or 0 (the one of the template).' % OWN_MATRIX)
matrix_sha = []

# The commit the action of ncmake is pinned to, asked for once a run and only
# when a workflow needs it; None when the API does not answer.
def matrix_pin():
    if not matrix_sha:
        try:
            matrix_sha.append(json.loads(fetch(os.environ['wf_matrix_commits']))[0]['sha'])
        except Exception as exc:
            print('WARNING: the commit of the action version-matrix is unavailable (%s)' % exc, file=sys.stderr)
            matrix_sha.append(None)
    return matrix_sha[0]

# Returns the text and the commit of the action it now uses, None for a text
# left as it is.
def own_matrix(text, name):
    if OWN_MATRIX == '0' or not MATRIX_USES.search(text):
        return text, None
    sha = matrix_pin()
    if not sha:
        raise RuntimeError('no commit to pin the action version-matrix to')
    use = 'ernolf/ncmake-workflows/version-matrix@%s # %s' % (sha, os.environ['wf_matrix_ref'])
    print('  %s: nextcloud-version-matrix -> version-matrix of ncmake' % name)
    return MATRIX_USES.sub(lambda m: m.group(1) + use, text), sha

# Whether an installed file has the other version matrix than wf_own_matrix asks
# for, or an older commit of the one of ncmake. The lock names the commit of a
# replaced action, so a workflow whose source uses that action by itself stays.
def matrix_outdated(path, li):
    pin = li.get('version-matrix')
    if OWN_MATRIX == '0':
        return pin is not None
    if pin:
        return matrix_pin() not in (None, pin)
    with open(path, encoding='utf-8') as f:
        return MATRIX_USES.search(f.read()) is not None

def state(name, entry, lock):
    path = os.path.join(WF_DIR, name)
    exists = os.path.exists(path)
    li = lock.get(name)
    if li and exists:
        if file_hash(path) != li['hash']:
            return 'modified'
        if entry and (entry['sha'] != li['sha'] or matrix_outdated(path, li)):
            return 'update available'
        return 'installed'
    if li:
        return 'missing'
    if exists:
        return 'unmanaged'
    return ''

def cmd_list():
    lock = load_lock()
    cat = catalog()
    rows = []
    for n in sorted(cat):
        rows.append((n, cat[n]['src'], state(n, cat[n], lock), description(cat[n])))
    for n in sorted(lock):
        if n not in cat:
            rows.append((n, lock[n].get('source', '?'), 'gone upstream', ''))
    if not rows:
        print('(no workflows found - all sources unavailable?)')
        return
    w1 = max(max(len(r[0]) for r in rows), len('WORKFLOW')) + 2
    w2 = max(max(len(r[1]) for r in rows), len('SOURCE')) + 2
    w3 = max(max(len(r[2]) for r in rows), len('STATUS')) + 2
    print('%-*s%-*s%-*s%s' % (w1, 'WORKFLOW', w2, 'SOURCE', w3, 'STATUS', 'DESCRIPTION'))
    for r in rows:
        print('%-*s%-*s%-*s%s' % (w1, r[0], w2, r[1], w3, r[2], r[3]))

def install(names, lock, cat):
    failed = False
    written = []
    for name in names:
        if not re.search(r'\.ya?ml$$', name):
            name += '.yml'
        entry = cat.get(name)
        if entry is None:
            print('ERROR: no workflow named %s in any source (see make workflows-list)' % name, file=sys.stderr)
            failed = True
            continue
        text = fetch(entry['raw']).decode('utf-8')
        text = substitute(text, name)
        text = rewrite_runners(text, name)
        text = fix_template(text, name)
        try:
            text, pin = own_matrix(text, name)
        except RuntimeError as exc:
            print('ERROR: %s not written: %s' % (name, exc), file=sys.stderr)
            failed = True
            continue
        path = os.path.join(WF_DIR, name)
        os.makedirs(WF_DIR, exist_ok=True)
        verb = 'updated' if os.path.exists(path) else 'installed'
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
        lock[name] = {'source': entry['src'], 'sha': entry['sha'], 'hash': file_hash(path)}
        if pin:
            lock[name]['version-matrix'] = pin
        written.append(path)
        print('%s: %s' % (verb, path))
        # COMMIT=1 / PR=1 describe each workflow in the pull request body.
        desc_file = os.environ.get('wf_desc_file')
        if desc_file:
            with open(desc_file, 'a', encoding='utf-8', newline='\n') as f:
                f.write('%s\t%s\n' % (name, description(entry)))
    save_lock(lock)
    added = add_licenses(written + [LOCK + '.license'])
    # The make recipes stage and name the added license texts.
    lic_file = os.environ.get('wf_license_file')
    if lic_file:
        with open(lic_file, 'a', encoding='utf-8', newline='\n') as f:
            f.writelines(p + '\n' for p in added)
    if failed:
        sys.exit(1)

def cmd_update():
    lock = load_lock()
    if not lock:
        print('(no managed workflows - install some with make workflows-install W=...)')
        return
    cat = catalog()
    todo = []
    # The lint workflows whose make target finds a file to check, as the recipe
    # read them from make lint-applicable: one the repository lacks comes in.
    for target in os.environ.get('wf_lint_add', '').split():
        name = target + '.yml'
        if name in lock or name not in cat:
            continue
        if state(name, cat[name], lock) == 'unmanaged':
            print('skipped (finds files to check, but %s is not managed): %s' % (name, target))
            continue
        print('added (finds files to check): %s' % name)
        todo.append(name)
    for name in sorted(lock):
        st = state(name, cat.get(name), lock)
        if st == 'modified':
            print('skipped (locally modified - reinstall via workflows-install to discard): %s' % name)
        elif name not in cat:
            print('skipped (gone upstream): %s' % name)
        elif st in ('update available', 'missing') or (st == 'installed' and needs_fix(name)):
            todo.append(name)
        else:
            print('up to date: %s' % name)
    if todo:
        install(todo, lock, cat)

cmd = sys.argv[1]
if cmd == 'list':
    cmd_list()
elif cmd == 'install':
    install(sys.argv[2:], load_lock(), catalog())
elif cmd == 'update':
    cmd_update()
else:
    sys.exit('unknown command: %s' % cmd)
endef
export wf_tool

wf_run = mkdir -p "$(cache_dir)" && printf '%s\n' "$$wf_tool" > "$(cache_dir)/ncmake_workflows.py" && ncmake_retry_sh='$(ncmake_retry_sh)' wf_runner_rewrite='$(wf_runner_rewrite)' python3 "$(cache_dir)/ncmake_workflows.py"

# COMMIT / PR: by default both targets only rewrite the files in place - that is
# what the workflow updater relies on, so it stays flag-free. COMMIT=1 puts the
# refresh on its own branch and commits it (like 'make version') without pushing;
# PR=1 additionally pushes and opens the pull request via gh, and implies COMMIT=1.
# Both run on main or on a stable* maintenance branch: a line keeps the set of
# workflows of the tag it started from, and the updater refreshes them there too.
# COMMIT, PR, BODY and the branch flow they use are defined in the core.

# Pull-request body (the commit itself stays lean: title + bullets): the bullets, a
# rule, then BODY or, without it, one paragraph per workflow with its description
# followed by this sentence. Kept in make variables and exported so the backticks
# survive into the shell as literal text instead of being taken for command
# substitution.
define wf_install_body
`make workflows-install` added these ncmake-managed workflows from their sources (the app's .ncmake/workflows/, ernolf/ncmake-workflows, nextcloud/.github). Review the diff and merge.
endef
define wf_update_body
`make workflows-update` refreshed these ncmake-managed workflows from their sources (the app's .ncmake/workflows/, ernolf/ncmake-workflows, nextcloud/.github) and added the lint workflows whose make target finds a file to check here. Locally modified workflows are left untouched. Review the diff and merge.
endef
export wf_install_body
export wf_update_body

# Finishes the core branch flow for the workflow targets: stages the workflow
# directory and the license texts the run added, and derives one bullet per
# actually changed workflow and per added license text, so install and update
# share the same shape and a no-op discards cleanly. The pull request text is one paragraph per workflow with its
# description, followed by the target's sentence.
define wf_flow
wf_branch_finish() {
    branch="$$1"; title="$$2"; body="$$3"; pr="$$4"
    git add "$(wf_dir)"
    lics=$$(cat "$(cache_dir)/wf_licenses" 2>/dev/null)
    test -z "$$lics" || git add -- $$lics
    names=$$(git diff --cached --name-only -- "$(wf_dir)" | grep -E '\.ya?ml$$' | sed 's#.*/##')
    bullets=$$(printf '%s\n' $$names $$lics | sed 's#^#- #')
    text=$$(for n in $$names; do
        d=$$(awk -F '\t' -v n="$$n" '$$1 == n { print $$2; exit }' "$(cache_dir)/wf_descriptions" 2>/dev/null)
        printf '**%s**%s\n\n' "$$n" "$${d:+: $$d}"
    done; printf '%s\n' "$$body")
    flow_branch_finish "$$branch" "$$title" "$$bullets" "$$text" "$$pr"
}
endef
export wf_flow

# A line keeps the set of workflows of the tag it started from, so only a branch
# other than stable* gains the lint workflows that would find a file to check;
# the lint module names them. Without that module nothing is added.
wf_lint_detect = case "$$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" in stable*) wf_lint_add= ;; \
	*) $(if $(value lint_targets),wf_lint_add=$$($(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory lint-applicable) || exit 1,\
		echo "No lint module loaded (make dev-init): no lint workflow is added." >&2; wf_lint_add=) ;; esac; export wf_lint_add

.PHONY: workflows workflows-list workflows-install workflows-update

# 'make workflows' alone gives the overview; the old core target of the same
# name (fixed list, no state) is superseded by this module.
workflows: workflows-list

workflows-list:
	@$(wf_run) list

workflows-install:
	@test -n "$(W)" || { echo "Usage: make workflows-install W=\"<name>[,<name>...]\"   (names from 'make workflows-list')" >&2; exit 1; }
	@$(if $(BODY),test -r "$(BODY)" || { echo "BODY=$(BODY) is not a readable file" >&2; exit 1; };) names="$$(echo '$(W)' | tr ',' ' ')"; \
	commit="$(COMMIT)"; pr="$(PR)"; if [ "$$pr" = "1" ]; then commit=1; fi; \
	rm -f "$(cache_dir)/wf_licenses"; export wf_license_file="$(cache_dir)/wf_licenses"; \
	if [ "$$commit" != "1" ]; then \
		$(wf_run) install $$names || exit 1; \
		echo "Review and commit: git add $(wf_dir)/ $$(cat "$$wf_license_file" 2>/dev/null | tr '\n' ' ')"; \
	else \
		eval "$$branch_flow"; eval "$$wf_flow"; \
		flow_branch_start ncmake/ci/workflows-install || exit 1; \
		rm -f "$(cache_dir)/wf_descriptions"; export wf_desc_file="$(cache_dir)/wf_descriptions"; \
		$(wf_run) install $$names || { flow_branch_abort "$$branch"; echo "install failed - branch discarded." >&2; exit 1; }; \
		wf_branch_finish "$$branch" "ci: install managed CI workflows" "$$wf_install_body" "$$pr"; \
	fi

workflows-update:
	@$(if $(BODY),test -r "$(BODY)" || { echo "BODY=$(BODY) is not a readable file" >&2; exit 1; };) commit="$(COMMIT)"; pr="$(PR)"; if [ "$$pr" = "1" ]; then commit=1; fi; \
	$(wf_lint_detect); \
	rm -f "$(cache_dir)/wf_licenses"; export wf_license_file="$(cache_dir)/wf_licenses"; \
	if [ "$$commit" != "1" ]; then \
		$(wf_run) update; \
		echo "Review and commit: git add $(wf_dir)/ $$(cat "$$wf_license_file" 2>/dev/null | tr '\n' ' ')"; \
	else \
		eval "$$branch_flow"; eval "$$wf_flow"; \
		flow_branch_start ncmake/ci/workflow-update || exit 1; \
		rm -f "$(cache_dir)/wf_descriptions"; export wf_desc_file="$(cache_dir)/wf_descriptions"; \
		$(wf_run) update || { flow_branch_abort "$$branch"; echo "update failed - branch discarded." >&2; exit 1; }; \
		wf_branch_finish "$$branch" "ci: update managed CI workflows from upstream" "$$wf_update_body" "$$pr"; \
	fi

define help_workflows
make workflows    (alias for workflows-list)

The CI workflow manager: installs GitHub Actions workflows from their sources
(the app's own folder .ncmake/workflows/, the templates of ernolf/ncmake-workflows
and those of nextcloud/.github, first listed wins) and keeps them updatable. See make help-workflows-list, -install, -update and
https://github.com/ernolf/ncmake/wiki/Workflows for the full picture.
endef

define help_workflows-list
make workflows-list

Lists every workflow the configured sources offer, with source, status and
description. Status per file: installed, update available (upstream changed, or
the file has the other version matrix than wf_own_matrix asks for, or an older
commit of the one of ncmake),
modified (local edits - never overwritten by workflows-update), missing (in the
lock but deleted locally), unmanaged (present but not installed through ncmake),
gone upstream (managed but no longer offered). Discovery is live via the GitHub
API, so new upstream workflows appear without any ncmake update.

Sources, first listed wins a name collision: local (the folder .ncmake/workflows/
of the app, wf_local_dir), the ones ncmake.mk adds with wf_sources += <source>,
ncmake (ernolf/ncmake-workflows at main, NCMAKE_WORKFLOWS_REF=<ref> for another
branch or a tag) and nextcloud (nextcloud/.github). A source is owner/repo,
optionally with @<ref> and :<dir> (default workflows), or a name with
wf_src_<name>_list and wf_src_<name>_raw URLs. Each remote source costs one
GitHub API call; GITHUB_TOKEN or GH_TOKEN raises the anonymous limit.
endef

define help_workflows-install
make workflows-install W="<name>[,<name>...]" [COMMIT=1|PR=1 [BODY=<path>]]

Fetches the named workflows (the .yml suffix is optional; separate several with
a comma or a space), replaces GitHub's template placeholders ($$default-branch
from the origin HEAD; $$protected-branches and $$cron-daily are warned about and
left as-is), rewrites the
org-scoped runner labels of data/github-runners.json to ubuntu-latest so the
templates run outside that org (unless your origin owner is wf_runner_org, in
which case the labels are kept), fixes the template defects ncmake knows of
(the repeated --threads of psalm.yml and psalm-matrix.yml; a fix whose text is
gone upstream is warned about), puts the action version-matrix of
ernolf/ncmake-workflows in place of nextcloud-libraries/nextcloud-version-matrix,
pinned to its newest commit, unless wf_own_matrix is 0 (the default when your
origin owner is nextcloud, 1 for every other), writes them into
.github/workflows/ and records source, upstream sha and content hash in
.ncmake-workflows.json, with a .license sidecar next to it. A license that a
written file or the sidecar names (wf_lock_license, default CC0-1.0) and that
LICENSES/ lacks is added from the SPDX license list, so make reuse stays green;
a LicenseRef-* cannot be fetched and stops the run. A repository without
LICENSES/ and REUSE.toml gets no license texts. Commit the lock, its .license
and the added texts together with the workflows. Reinstalling an existing file
overwrites it, which also adopts an unmanaged file or discards local
modifications.

Without flags it only writes the files and reminds you to commit. COMMIT=1 runs
from main or a stable* branch, commits the result on branch
ncmake/ci/workflows-install (on stableX.Y: ncmake/ci/workflows-install-stableX.Y,
one bullet per installed workflow) and prints the push command without pushing -
amend it first if you like. PR=1 implies COMMIT=1 and additionally pushes and
opens the pull request via gh, against the branch it started from. On a stable*
branch this brings a workflow that main gained later to the line. The pull
request body is the bullet list, a rule, and a paragraph per workflow with its
description from the source; BODY=<path> puts the text of that file there
instead. See https://github.com/ernolf/ncmake/wiki/Workflows.

  make workflows-install W=reuse
  make workflows-install W="lint-php,lint-info-xml,psalm-matrix"
  make workflows-install W=reuse COMMIT=1
  make workflows-install W="lint-php psalm-matrix" PR=1
  make workflows-install W="lint-php psalm-matrix" PR=1 BODY=pr-body.md
endef

define help_workflows-update
make workflows-update [COMMIT=1|PR=1 [BODY=<path>]]

Brings every managed workflow to the current upstream state: 'update available'
and 'missing' files are reinstalled, and so is a file that still lacks a fix
of workflows-install or has the other version matrix than wf_own_matrix asks
for, so a changed wf_own_matrix takes effect here; locally modified files are
skipped with a note, up-to-date files are left alone. A license text an updated
file needs is added as for workflows-install. Run it from time to time (or after
a workflows-list showed updates) and commit the result.

It also adds the lint workflows the repository lacks whose make target would
find a tracked file to check, as make lint-applicable prints them: a repository
that gains shell scripts gains lint-shell. Only off the stable* branches, since
a line keeps the set of workflows of the tag it started from, and only with the
lint module loaded. A file of that name that ncmake does not manage stays.

Without flags it only writes the files and reminds you to commit - that is what
the automatic updater relies on. COMMIT=1 runs from main or a stable* branch,
commits the result on branch ncmake/ci/workflow-update (on stableX.Y:
ncmake/ci/workflow-update-stableX.Y, one bullet per updated workflow) and prints
the push command without pushing. PR=1 implies COMMIT=1 and additionally pushes
and opens the pull request via gh, against the branch it started from - the same
thing the updater does for you on the default branch and on every stable* branch
whose workflows ncmake manages, there from ncmake/ci/workflow-update-<branch>.
The pull request body is built as for workflows-install, BODY=<path> included.
See https://github.com/ernolf/ncmake/wiki/Workflows.

  make workflows-update COMMIT=1
  make workflows-update PR=1
endef

help::
	@echo ""
	@echo "$(ch)CI workflows (developer module):$(c0)"
	@echo "  $(ct)workflows-list$(c0)       List available workflows (app folder, ncmake, nextcloud) with status"
	@echo "  $(ct)workflows-install$(c0) $(cv)W=...$(c0)  Install workflows into .github/workflows/ (names from the list)"
	@echo "  $(ct)workflows-update$(c0)     Update all managed workflows (locally modified ones are skipped),"
	@echo "                       add the lint workflows that would find a file to check"
	@echo "    $(cd)add $(cv)COMMIT=1$(cd) to commit on a branch, or $(cv)PR=1$(cd) to commit and open the PR$(c0)"
