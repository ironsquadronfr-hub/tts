#!/usr/bin/env python3
"""Check a beta release cut with --assets-map before it is published.

    python3 loader/check_release_assets.py RELEASE_DIR loader/assets-map.csv SWL_ASSETS_CHECKOUT

Fails (exit 1) when:
  - an address of the map is still loaded from its old host (anywhere but as a
    lookup-table key);
  - an address the release loads is on a host outside the allowed list;
  - a file of our store the release points at is missing from the store's
    manifest, differs from it on disk, or is not served by GitHub at that size;
  - a file replaced in the store (manifest column `remplace`) is named anywhere
    without the version build_release.py gives it (?v=<first 8 of its sha256>),
    or with a stale one: TTS would keep showing the old file from its cache.
"""
import concurrent.futures as cf
import csv
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_release as br  # noqa: E402  (the store's address and the patterns)

STORE = br.ASSET_STORE
QUOTED_URL = br.QUOTED_URL
KEY_BEFORE = br.KEY_BEFORE

# Hosts the beta may still load from, on purpose.
ALLOWED = {
    'legion.takras.net': 'Takras card art',
    'takras.net': 'Takras card art',
    'drive.usercontent.google.com': 'our rulebooks on Google Drive',
    'www.google-analytics.com': 'usage counter, not a file',
    'github.com': 'the loader itself, links',
    'api.github.com': 'veil backdrops listing',
    'go.swlegion.dev': 'links shown to players',
    'docs.google.com': 'link in a comment',
}


def loaded_addresses(text):
    for m in QUOTED_URL.finditer(text):
        if not KEY_BEFORE.search(text, max(0, m.start() - 8), m.start()):
            yield m.group(1)


def status(u):
    """HTTP status of u. A 404 is confirmed by a real GET a moment later: in a
    run of a few hundred HEAD requests, Steam's CDN answered 404 for 65 files
    that served fine just after (2026-11-26), and they passed as dead."""
    def ask(method):
        req = urllib.request.Request(u, method=method, headers={'User-Agent': 'swl-release-check'})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                if method == 'GET':
                    r.read(1)
                return r.status
        except urllib.error.HTTPError as e:
            return e.code
        except Exception as e:  # noqa: BLE001
            return str(e)
    code = ask('HEAD')
    if code in (404, 410):
        time.sleep(1)
        code = ask('GET')
    return code


def main(argv):
    if len(argv) != 4:
        sys.exit(__doc__)
    rel, map_path, store = argv[1:]
    mapping = {r['url']: r['fichier'] for r in csv.DictReader(open(map_path, encoding='utf-8'))}
    text = ''
    for name in ('brain.lua', 'objects.jsonl', 'ui.xml', 'manifest.json'):
        text += open(os.path.join(rel, name), encoding='utf-8').read() + '\n'
    errors = []

    loaded = set(loaded_addresses(text))
    old = sorted(u for u in loaded if u in mapping)
    errors += ['still loaded from its old host: ' + u for u in old]
    ours = sorted(u for u in loaded if u.startswith(STORE))
    others = sorted(u for u in loaded if not u.startswith(STORE) and u not in mapping)
    dead, allowed = [], []
    for u in others:
        host = urlparse(u).netloc
        if host in ALLOWED or 'ironsquadronfr-hub/' in u:
            allowed.append(u)
            continue
        if urlparse(u).path in ('', '/'):
            allowed.append(u)
            continue  # a bare host, the start of an address built in code
        # Tolerated only if it is already dead: nothing left to bring home.
        code = status(u)
        if code in (404, 410):
            dead.append(u)
        elif code == 200:
            errors.append('outside host, still alive: ' + u)
        elif isinstance(code, int):
            errors.append('outside host, HTTP %d: %s' % (code, u))
        else:
            errors.append('outside host, unreachable (%s): %s' % (code, u))

    manifest = {}
    with open(os.path.join(store, 'MANIFEST.csv'), encoding='utf-8', newline='') as f:
        for r in csv.DictReader(f):
            manifest[r['fichier']] = r
    versions = {n: r['sha256'][:8] for n, r in manifest.items() if (r.get('remplace') or '').strip()}
    for u in ours:
        name, _, query = u[len(STORE):].partition('?')
        if name in versions and query != 'v=' + versions[name]:
            errors.append('replaced file loaded without its version v=%s: %s' % (versions[name], u))
        elif name not in versions and query.startswith('v='):
            errors.append('version on a file never replaced: ' + u)
    for name, v in versions.items():
        # the bare file names of the game controller's tables (full addresses
        # are checked above)
        for m in re.finditer(r'(?<=")%s(\?v=[0-9a-f]+)?(?=\\?")' % re.escape(name), text):
            if m.group(1) != '?v=' + v:
                errors.append('replaced file named without its version v=%s: %s' % (v, text[max(0, m.start() - 60):m.end() + 2]))
    files = ({u[len(STORE):].split('?')[0] for u in ours} | set(mapping.values())) - {''}
    # A prefix ending in "_" or "/" is a family of files whose names the code
    # builds at play time (the computer screen's images: COMPUTER_ASSET_BASE ..
    # "corner_fill_tl.png"; the table's leather: "table/" .. "leather_trim.obj"):
    # every file of the store with that prefix is checked.
    for prefix in [n for n in files if n.endswith(('_', '/'))]:
        files.discard(prefix)
        family = [n for n in manifest if n.startswith(prefix)]
        if not family:
            errors.append('no file in the manifest starts with: ' + prefix)
        files.update(family)
    # The veil backdrops are listed by the GitHub API at play time, not by
    # the manifest: they are left out.
    files = sorted(n for n in files if not n.startswith('veil-backdrops/'))
    for name in files:
        path = os.path.join(store, 'assets', name)
        if name not in manifest:
            errors.append('not in the manifest: ' + name)
        elif not os.path.exists(path):
            errors.append('not in the store checkout: ' + name)
        elif hashlib.sha256(open(path, 'rb').read()).hexdigest() != manifest[name]['sha256']:
            errors.append('differs from the manifest: ' + name)

    def served(name):
        # a replaced file is asked with its version, past GitHub's 5-minute cache
        url = STORE + name + ('?v=' + versions[name] if name in versions else '')
        req = urllib.request.Request(url, method='HEAD', headers={'User-Agent': 'swl-release-check'})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                size = r.headers.get('Content-Length')
        except Exception as e:  # noqa: BLE001
            return name, 'not served (%s)' % e
        want = manifest.get(name, {}).get('octets')
        if want and size != want:
            return name, 'served at %s bytes, manifest says %s' % (size, want)
        return name, None
    with cf.ThreadPoolExecutor(16) as ex:
        for name, err in ex.map(served, files):
            if err:
                errors.append(err + ': ' + name)

    print('%d addresses loaded from our store, %d files checked on GitHub, %d other addresses on allowed hosts' % (
        len(ours), len(files), len(allowed)))
    for u in allowed:
        print('  allowed: %s (%s)' % (u, ALLOWED.get(urlparse(u).netloc, 'ours or a bare host')))
    for u in dead:
        print('  already dead (404), nothing to bring home: ' + u)
    if errors:
        print('%d PROBLEMS' % len(errors))
        for e in errors[:50]:
            print('  ' + e)
        sys.exit(1)
    print('OK')


if __name__ == '__main__':
    main(sys.argv)
