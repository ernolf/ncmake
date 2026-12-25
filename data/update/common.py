# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# What every extraction script of data/ shares: reading a source through
# lib/retry.sh, as the core reads one, and writing one file.
#
# A file is rewritten only when its values change. Its sources and its read date
# then name the reading that brought the change, so a source that moves on without
# changing a value, a branch head or a patch release, opens no pull request.

import datetime
import json
import os
import subprocess
import tempfile

DATA_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The retry of the core, from the same checkout: it tries a call up to RETRY_MAX
# times, 1, 2 and 5 seconds apart and then RETRY_PAUSE seconds, and names each
# failed try on stderr.
RETRY = os.path.join(os.path.dirname(DATA_DIR), 'lib', 'retry.sh')


def fetch(url, missing_ok=False, binary=False, headers=None):
    """The body of url as text, or as bytes with binary. With missing_ok, a 404
    returns None: the path does not exist at that ref, which is an answer, not a
    failure. An empty body then counts as missing too."""
    lines = ['User-Agent: ncmake-data-update'] + ['%s: %s' % h for h in (headers or {}).items()]
    token = os.environ.get('GITHUB_TOKEN')
    if token and url.startswith('https://api.github.com/'):
        lines.append('Authorization: Bearer ' + token)
    # The headers go to curl in a file only this user can read, so a token does not
    # show in the process list.
    fd, hdr = tempfile.mkstemp()
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            f.write(''.join(line + '\n' for line in lines))
        run = subprocess.run(['sh', RETRY] + (['--missing-ok'] if missing_ok else []) + ['curl', '-fsSL', '--connect-timeout', '60', '--speed-time', '60', '--speed-limit', '1', '-H', '@' + hdr, url], stdout=subprocess.PIPE)
    finally:
        os.unlink(hdr)
    if run.returncode != 0:
        raise RuntimeError('curl %s failed (exit %d)' % (url, run.returncode))
    if missing_ok and not run.stdout:
        return None
    return run.stdout if binary else run.stdout.decode('utf-8')


def ls_remote(repo, *patterns, kind='--heads'):
    """[(sha, ref)] of git ls-remote; kind is --heads, --tags or '' for any ref."""
    args = ['git', 'ls-remote'] + ([kind] if kind else []) + (['--refs'] if kind == '--tags' else []) + [repo] + list(patterns)
    # A transfer that stalls for 120 seconds fails the try, as one of curl does in
    # fetch().
    env = dict(os.environ, GIT_HTTP_LOW_SPEED_LIMIT='1', GIT_HTTP_LOW_SPEED_TIME='120')
    out = subprocess.run(['sh', RETRY] + args, stdout=subprocess.PIPE, text=True, encoding='utf-8', env=env, check=True).stdout
    return [tuple(line.split('\t', 1)) for line in out.splitlines() if '\t' in line]


def write(name, about, sources, values):
    """Writes data/<name>.json when values differ from the file's; returns
    whether it did."""
    path = os.path.join(DATA_DIR, name + '.json')
    try:
        with open(path, 'r', encoding='utf-8') as f:
            if json.load(f).get('values') == values:
                print('%s.json: unchanged' % name)
                return False
    except FileNotFoundError:
        pass
    doc = {
        'about': about,
        'generated_by': 'data/update/%s.py' % name,
        'read': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'),
        'sources': sources,
        'values': values,
    }
    tmp = path + '.new'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(doc, f, indent=2, ensure_ascii=False)
        f.write('\n')
    os.replace(tmp, path)
    print('%s.json: updated' % name)
    return True
