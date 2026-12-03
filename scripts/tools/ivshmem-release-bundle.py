#!/usr/bin/env python3
"""Append ivshmem files to a platform archive and verify every original member."""

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import subprocess
import tarfile
from tempfile import TemporaryDirectory


def member_path(name):
    path = PurePosixPath(name)
    if path.is_absolute() or '..' in path.parts:
        raise ValueError(f'unsafe archive path: {name!r}')
    return path


def inventory(archive):
    members = {}
    for entry in archive:
        path = member_path(entry.name)
        if path in members:
            raise ValueError(f'duplicate archive path: {entry.name!r}')
        sha256 = None
        if entry.isfile():
            with archive.extractfile(entry) as contents:
                digest = hashlib.sha256()
                for chunk in iter(lambda: contents.read(1024 * 1024), b''):
                    digest.update(chunk)
                sha256 = digest.hexdigest()
        members[path] = (entry.name, entry.type, entry.linkname, entry.mode,
                         entry.uid, entry.gid, entry.devmajor, entry.devminor, sha256)
    return members


def allowed(path, platform):
    if platform == 'orangepi':
        return path.parts[0] in {'ivshmem', 'ivshmem-rk3588'}
    return path.parts[0] == 'ivshmem-mix' or str(path) in {
        'arceos/arceos-ivshmem-publisher.bin',
        'arceos/arceos-ivshmem-subscriber.bin',
    }


def append_files(archive, additions, original, platform):
    added = set()
    for source in sorted(additions.rglob('*')):
        path = PurePosixPath(source.relative_to(additions).as_posix())
        if source.is_symlink() or not (source.is_file() or source.is_dir()):
            raise ValueError(f'unsupported new member: {path}')
        if path in original:
            # The overlay's arceos directory is only a container for new guests.
            if (platform == 'qemu-aarch64' and path == PurePosixPath('arceos')
                    and source.is_dir() and original[path][1] == tarfile.DIRTYPE):
                continue
            raise ValueError(f'overlay would replace {path}')
        if not allowed(path, platform):
            raise ValueError(f'unexpected overlay path: {path}')
        for parent in path.parents:
            if parent in original and original[parent][1] != tarfile.DIRTYPE:
                raise ValueError(f'overlay parent is not a directory: {parent}')
        archive.add(source, arcname=f'./{path}', recursive=False)
        added.add(path)
    if not added:
        raise ValueError('the ivshmem overlay is empty')
    return added


def build_bundle(platform, base, additions, output):
    if not additions.is_dir() or output.exists():
        raise ValueError('use an existing overlay directory and a new output file')
    with TemporaryDirectory(prefix='.ivshmem-bundle-', dir=output.parent) as directory:
        raw = Path(directory) / 'bundle.tar'
        packed = Path(directory) / 'bundle.tar.xz'
        with raw.open('wb') as stream:
            subprocess.run(['xz', '-dc', '--', base], stdout=stream, check=True)
        with tarfile.open(raw, 'r:') as archive:
            original = inventory(archive)
        with tarfile.open(raw, 'a') as archive:
            added = append_files(archive, additions, original, platform)
        with packed.open('wb') as stream:
            subprocess.run(['xz', '-T2', '-3', '-c', '--', raw], stdout=stream, check=True)
        with subprocess.Popen(['xz', '-dc', '--', packed], stdout=subprocess.PIPE) as process:
            with tarfile.open(fileobj=process.stdout, mode='r|') as archive:
                final = inventory(archive)
            for _ in iter(lambda: process.stdout.read(1024 * 1024), b''):
                pass
            if process.wait():
                raise ValueError(f'{platform}: final archive failed to decompress')
        for path, entry in original.items():
            if final.get(path) != entry:
                raise ValueError(f'{platform}: original member changed: {path}')
        if final.keys() - original.keys() != added:
            raise ValueError(f'{platform}: unexpected member set')
        for path in added:
            expected = additions / path
            if expected.is_file():
                with expected.open('rb') as stream:
                    digest = hashlib.file_digest(stream, 'sha256').hexdigest()
                if final[path][-1] != digest:
                    raise ValueError(f'{platform}: new member changed: {path}')
        packed.rename(output)
    return {'platform': platform, 'original_members': len(original),
            'original_nondirectories': sum(entry[1] != tarfile.DIRTYPE for entry in original.values()),
            'added_members': {str(path): final[path][-1] for path in sorted(added)}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=('orangepi', 'qemu-aarch64'))
    parser.add_argument('base', type=Path)
    parser.add_argument('additions', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    result = build_bundle(args.platform, args.base, args.additions, args.output)
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
