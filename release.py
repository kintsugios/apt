"""The release of update-release.sh and release-incoming.yml: old <repository> | merge <old> <new> | upload <repository>"""
import functools, hashlib, json, os, re, subprocess, sys, time, urllib.error, urllib.request

KEEP = 2  # versions of each package
TAG = 'apt'
API = 'https://api.github.com/repos/'


def call(method, url, data=None, kind='application/json', length=None):
    headers = {'Accept': 'application/vnd.github+json', 'Content-Type': kind}
    if os.environ.get('RELEASE_TOKEN'):
        headers['Authorization'] = 'Bearer ' + os.environ['RELEASE_TOKEN']
    if length is not None:
        headers['Content-Length'] = str(length)
    with urllib.request.urlopen(urllib.request.Request(url, data, headers, method=method), timeout=900) as answer:
        body = answer.read()
    return json.loads(body) if body else None


def stanzas(text):
    return [s for s in text.strip().split('\n\n') if s.strip()]


def field(stanza, name):
    return re.search(rf'^{name}: (.*)$', stanza, re.M).group(1)


def old(repository):
    # The address apt reads, which needs no token
    try:
        with urllib.request.urlopen(f'https://github.com/{repository}/releases/download/{TAG}/Packages', timeout=60) as answer:
            sys.stdout.write(answer.read().decode())
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise


def merge(old_file, new_file):
    def newer(a, b):
        a, b = field(a, 'Version'), field(b, 'Version')
        return 0 if a == b else 1 if subprocess.run(['dpkg', '--compare-versions', a, 'lt', b]).returncode == 0 else -1
    packages = {}
    for path in (old_file, new_file):
        for stanza in stanzas(open(path).read()):
            have = packages.setdefault(field(stanza, 'Package'), {})
            known = have.get(field(stanza, 'Version'))
            # A published version never changes: apt would refuse the other file
            if known and field(known, 'SHA256') != field(stanza, 'SHA256'):
                sys.exit(f"{field(stanza, 'Package')} {field(stanza, 'Version')} is published with other contents")
            have[field(stanza, 'Version')] = known or stanza
    for name in sorted(packages):
        for stanza in sorted(packages[name].values(), key=functools.cmp_to_key(newer))[:KEEP]:
            print(stanza, end='\n\n')


def upload(repository):
    try:
        release = call('GET', f'{API}{repository}/releases/tags/{TAG}')
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        release = call('POST', f'{API}{repository}/releases', json.dumps({
            'tag_name': TAG, 'name': 'Package source', 'make_latest': 'false',
            'body': 'The files of the apt source, see README.md. Written by the build, signed with the key of KintsugiOS.'}).encode())
    there = {}
    page = 1
    while assets := call('GET', f"{API}{repository}/releases/{release['id']}/assets?per_page=100&page={page}"):
        there.update({a['name']: a for a in assets})
        page += 1
    wanted = {os.path.basename(field(s, 'Filename')) for s in stanzas(open('Packages').read())}
    address = release['upload_url'].split('{')[0]

    def put(name, as_name):
        with open(name, 'rb') as file:
            return call('POST', f'{address}?name={as_name}', file, 'application/octet-stream', os.path.getsize(name))

    # Packages first; the lists are swapped by renaming, which takes seconds
    for name in sorted(wanted):
        if name in there and there[name]['state'] == 'uploaded':
            continue
        if name in there:
            call('DELETE', there[name]['url'])
        print('new:', name, flush=True)
        asset = put(name, name)
        digest = 'sha256:' + hashlib.file_digest(open(name, 'rb'), 'sha256').hexdigest()
        if asset['name'] != name or asset.get('digest') not in (None, digest):
            sys.exit(f"GitHub made {asset['name']} {asset.get('digest')} of {name} {digest}")
    lists = ['Packages', 'Packages.gz', 'InRelease']
    for name in lists:
        if name + '.new' in there:
            call('DELETE', there[name + '.new']['url'])
    fresh = {name: put(name, name + '.new') for name in lists}
    for name in lists:
        if name in there:
            call('DELETE', there[name]['url'])
        call('PATCH', fresh[name]['url'], json.dumps({'name': name}).encode())
    for name, asset in there.items():
        if name.endswith('.deb') and name not in wanted:
            call('DELETE', asset['url'])
            print('removed:', name)


if __name__ == '__main__':
    {'old': old, 'merge': merge, 'upload': upload}[sys.argv[1]](*sys.argv[2:])
