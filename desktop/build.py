"""Cross-build a self-contained BlankSound desktop archive on a Unix host."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
DSP = HERE.parent / 'macos' / 'Sources'
VERSION = '45.7.0'
TARGETS = {
    'windows': ('win32', '911cf1d9f6f0af55971f53a3e316b5c22706eaba6c54095f976446932c3cfd82'),
    'linux': ('linux', '12d485d751fd7b301898d7186704f8826e639d9d246be12edc7f3bb0090e768d')
}


def fetch(cache, name, url, expected):
    target = cache / name
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=cache) as td:
            incoming = Path(td) / name
            subprocess.run(['curl', '--fail', '--location', '--retry', '3', '--output', incoming, url], check=True)
            if hashlib.sha256(incoming.read_bytes()).hexdigest() != expected:
                raise ValueError(f'Bad checksum for {name}')
            incoming.replace(target)
    if hashlib.sha256(target.read_bytes()).hexdigest() != expected:
        raise ValueError(f'Bad checksum for {target}')
    return target


def build(args):
    cache = args.cache.resolve()
    out = args.out.resolve()
    cache.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)
    system, digest = TARGETS[args.target]
    win = system == 'win32'
    suffix = '.exe' if win else ''
    name = f'electron-v{VERSION}-{system}-x64.zip'
    runtime = fetch(cache, name, f'https://github.com/electron/electron/releases/download/v{VERSION}/{name}', digest)
    fetch(cache, 'miniaudio.h', 'https://raw.githubusercontent.com/mackron/miniaudio/0.11.23/miniaudio.h',
          '7e4f3f13c8fe66df2080ac3dd12a89193e3c2463cb7f067c798abd7331cd8ee6')
    zig = [args.zig] if args.zig else [sys.executable, '-m', 'ziglang']
    if subprocess.check_output(zig + ['version'], text=True).strip() != '0.14.1':
        raise ValueError('Use Zig 0.14.1')
    cc = zig + ['cc', '-target', 'x86_64-' + args.target + '-gnu', '-O2', '-s']
    version = (HERE.parent/'update/version.txt').read_text().strip()
    if json.loads((HERE/'app/package.json').read_text())['displayVersion'] != version:
        raise ValueError('Check update/version.txt')
    root = 'BlankSound'
    package = root + '-' + version + '-' + args.target + '-x64'
    with tempfile.TemporaryDirectory(dir=out) as directory:
        folder = Path(directory) / root
        with zipfile.ZipFile(runtime) as z:
            for info in z.infolist():
                f = Path(z.extract(info, folder))
                f.chmod(0o755 if f.is_dir() or info.external_attr >> 16 & 0o111 else 0o644)
        launcher = folder / ('BlankSound.exe' if win else 'blanksound')
        (folder / ('electron'+suffix)).rename(launcher)
        launcher.chmod(0o755)
        (folder / 'resources/default_app.asar').unlink(missing_ok=True)
        app = folder / 'resources/app'
        shutil.copytree(HERE/'app', app, ignore=shutil.ignore_patterns('bin', '.DS_Store', '*.log'))
        subprocess.run([sys.executable, HERE.parent/'artwork/build.py', app/'Models'], check=True)
        bins = app / 'bin'
        bins.mkdir()
        native = HERE / 'native'
        subprocess.run(cc + ['-I',cache,'-I',DSP,native/'audio.c',native/'device.c',DSP/'DSP.c',
                             '-o',bins/('audio'+suffix)], check=True)
        if not win:
            subprocess.run(cc + [native/'pods.c','-o',bins/'pods'], check=True)
        libs = ['-lws2_32','-lbthprops'] if win else []
        subprocess.run(cc + [native/'control.c',*libs,'-o',bins/('control'+suffix)], check=True)
        subprocess.run(['go','build','-buildvcs=false','-trimpath','-ldflags=-s -w','-o',bins/('update'+suffix),'.'],
                       cwd=HERE.parent/'update', check=True,
                       env={**os.environ,'CGO_ENABLED':'0','GOOS':args.target,'GOARCH':'amd64'})
        shutil.copy2(HERE.parent/'update/GO-LICENSE.txt',folder)
        for f in bins.glob('*.pdb'):
            f.unlink()
        for f in bins.iterdir():
            f.chmod(0o755)
        shutil.copy2(HERE/'Start.txt', folder)
        if win:
            archive = out / (package+'.zip')
            with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
                for f in sorted(folder.rglob('*')):
                    if f.is_file():
                        z.write(f,f.relative_to(directory))
        else:
            archive = out / (package+'.tar.gz')
            def clean(member):
                member.uid = member.gid = 0
                member.uname = member.gname = ''
                return member
            with tarfile.open(archive, 'w:gz',compresslevel=5) as tar:
                tar.add(folder,arcname=root,filter=clean)
        print(hashlib.sha256(archive.read_bytes()).hexdigest(), archive.name)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--target', required=True, choices=TARGETS)
    parser.add_argument('--cache', type=Path, default=HERE/'.cache')
    parser.add_argument('--out', type=Path, default=HERE/'dist')
    parser.add_argument('--zig', help='Path to zig. Defaults to python -m ziglang.')
    build(parser.parse_args())
