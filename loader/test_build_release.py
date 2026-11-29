#!/usr/bin/env python3
"""Tests of the store versioning in build_release.py.  python3 loader/test_build_release.py"""
import json
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_release as br  # noqa: E402

V = {'abc123.jpg': '1f2e3d4c', 'tray.obj': '99887766'}
S = br.ASSET_STORE
cases = [
    # a full address in Lua source
    ('local u = "%sabc123.jpg"' % S, 'local u = "%sabc123.jpg?v=1f2e3d4c"' % S),
    # a full address inside a JSON-encoded script (\"...\")
    (json.dumps({'LuaScript': 'u = "%sabc123.jpg"' % S}), json.dumps({'LuaScript': 'u = "%sabc123.jpg?v=1f2e3d4c"' % S})),
    # an object's field
    ('{"DiffuseURL":"%sabc123.jpg"}' % S, '{"DiffuseURL":"%sabc123.jpg?v=1f2e3d4c"}' % S),
    # a bare file name, value of a table the game controller builds addresses from
    ('["https://old/x.obj"] = "tray.obj",', '["https://old/x.obj"] = "tray.obj?v=99887766",'),
    (json.dumps({'LuaScript': '["https://old/x.obj"] = "tray.obj",'}), json.dumps({'LuaScript': '["https://old/x.obj"] = "tray.obj?v=99887766",'})),
    # a file replaced again: its old version is updated
    ('"%sabc123.jpg?v=00000000"' % S, '"%sabc123.jpg?v=1f2e3d4c"' % S),
    # a file never replaced is left alone
    ('"%sother.jpg"' % S, '"%sother.jpg"' % S),
    # a name that only ends like a replaced one is left alone
    ('"%sxabc123.jpg"' % S, '"%sxabc123.jpg"' % S),
    ('"my_tray.obj"', '"my_tray.obj"'),
]
failed = 0
for given, want in cases:
    got = br.version_files(given, V, {})
    if got != want:
        failed += 1
        print('FAIL\n  given %s\n  want  %s\n  got   %s' % (given, want, got))
# applied twice, nothing changes
twice = br.version_files(br.version_files(cases[0][0], V, {}), V, {})
if twice != cases[0][1]:
    failed += 1
    print('FAIL twice: ' + twice)
print('all passed' if not failed else '%d failed' % failed)
sys.exit(1 if failed else 0)
