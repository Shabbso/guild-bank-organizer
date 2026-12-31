#!/usr/bin/env python3
"""Build and verify a reproducible, TOC-checked addon ZIP with a SHA-256 manifest."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import zipfile
ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT / 'GuildBankOrganizer'


def load_entries(path):
    contents = path.read_text()
    entries = [line.strip() for line in contents.splitlines() if line.strip() and not line.startswith('#')]
    assert len(entries) == len(set(entries)), f'Duplicate load entry in {path.name}'
    for entry in entries:
        assert (ADDON / entry).is_file(), f'Missing TOC file: {entry}'
    return contents, entries


def build(flavor='mop'):
    toc_name = f'GuildBankOrganizer{"_Forever" if flavor == "forever" else ""}.toc'
    toc, entries = load_entries(ADDON / toc_name)
    version = re.search(r'^## Version: (.+)$', toc, re.M).group(1).strip()
    assert re.fullmatch(r'[0-9A-Za-z.-]+', version), 'Unsafe version name'
    declared = {entry for path in ADDON.glob('*.toc') for entry in load_entries(path)[1]}
    assert all(path.name in declared for path in ADDON.glob('*.lua')), 'Unloaded Lua module'
    media = [
        path.relative_to(ADDON).as_posix()
        for path in (ADDON / 'Media').rglob('*') if path.is_file() and not path.name.startswith('.')
    ]
    files = {
        f'GuildBankOrganizer/{name}': (ADDON / name).read_bytes()
        for name in [toc_name, *entries, *media]
    }
    files['GuildBankOrganizer/LICENSE'] = (ROOT / 'LICENSE').read_bytes()
    if flavor == 'forever':
        files['GuildBankOrganizer/README.md'] = (ROOT / 'docs/FOREVER.md').read_bytes()
    else:
        for name in ('README.md', 'CHANGELOG.md', 'ACKNOWLEDGMENTS.md'):
            files[f'GuildBankOrganizer/{name}'] = (ROOT / name).read_bytes()
        for name in ('MAINTENANCE_VALIDATION.md', 'RELEASE_CHECKLIST.md', 'PROFESSION_COVERAGE.md',
                     'adr/0001-operation-refresh-and-reference-loading.md'):
            files[f'GuildBankOrganizer/docs/{name}'] = (ROOT / 'docs' / name).read_bytes()
    assert all('/.' not in name for name in files), 'Hidden development file in package'
    manifest = {name: hashlib.sha256(data).hexdigest() for name, data in sorted(files.items())}
    files['GuildBankOrganizer/MANIFEST.sha256.json'] = (json.dumps(manifest, indent=2) + '\n').encode()
    dist = ROOT / 'dist'
    dist.mkdir(exist_ok=True)
    suffix = '-forever' if flavor == 'forever' else ''
    archive = dist / f'GuildBankOrganizer-{version}{suffix}.zip'
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for name, data in sorted(files.items()):
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.compress_type = zipfile.ZIP_DEFLATED
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            output.writestr(entry, data, compresslevel=9)
    with zipfile.ZipFile(archive) as check:
        assert check.testzip() is None
        assert set(check.namelist()) == set(files)
        for name, checksum in manifest.items():
            assert hashlib.sha256(check.read(name)).hexdigest() == checksum
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    archive.with_suffix('.zip.sha256').write_text(f'{digest}  {archive.name}\n')
    print(f'{archive}\nSHA-256 {digest}\nVerified {len(files)} packaged files')
    return archive


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--flavor', choices=('mop', 'forever'), default='mop')
    build(parser.parse_args().flavor)
