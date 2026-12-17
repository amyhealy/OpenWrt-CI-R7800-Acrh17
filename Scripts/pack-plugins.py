#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""把编译产出的插件包整理成一个扁平的 packages/ 目录。

只收 --include 里点名的包，外加它们缺在固件里的依赖；所有 .apk / .ipk 平铺在
packages/ 下，不再按 <架构>/<feed> 分层。

包之间的依赖用构建机自带的 host apk 读：apk3 的包里没有 .PKGINFO 文本，
必须 `apk adbdump` 才看得到 depends。老一些的 tar.gz 格式退回读 .PKGINFO，
.ipk（opkg）则从 ar 包里的 control.tar.* 读 control。
已经被同一次编译的固件装进去的依赖（.manifest 里有）不再重复打包。
"""

from __future__ import annotations

import argparse
import glob
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile

APK_EXTS = ('.apk', '.ipk')
# <名字>-<版本>，版本一定以数字开头
NAME_RE = re.compile(r'^(?P<name>.+?)-(?P<ver>\d.*)$')
DEP_SPLIT = re.compile(r'[\s<=>~()\[\]]+')


def pkg_name_from_file(path: str) -> str:
    base = os.path.basename(path)
    for ext in APK_EXTS:
        if base.endswith(ext):
            base = base[:-len(ext)]
            break
    m = NAME_RE.match(base)
    return m.group('name') if m else base


def parse_adbdump(text: str) -> dict:
    meta = {'name': None, 'version': None, 'depends': [], 'provides': []}
    in_info = False
    key = None

    for line in text.splitlines():
        if line.startswith('info:'):
            in_info = True
            key = None
            continue
        if not in_info:
            continue
        if line and not line.startswith(' '):
            break
        m = re.match(r'^  ([a-z0-9-]+):\s*(.*)$', line)
        if m:
            key, value = m.group(1), m.group(2).strip()
            if key in ('name', 'version') and value and not value.startswith('#'):
                meta[key] = value
            key = key if key in ('depends', 'provides') else None
            continue
        m = re.match(r'^    - (.*)$', line)
        if m and key in ('depends', 'provides'):
            meta[key].append(m.group(1).strip())

    return meta


def read_pkginfo(path: str) -> dict:
    """老格式（tar.gz 的 .apk / .ipk）里的 .PKGINFO。"""
    meta = {'name': None, 'version': None, 'depends': [], 'provides': []}
    try:
        with tarfile.open(path, 'r:*') as tar:
            raw = tar.extractfile('.PKGINFO').read().decode('utf-8', 'replace')
    except Exception:
        return meta

    for line in raw.splitlines():
        if ' = ' not in line:
            continue
        key, _, value = line.partition(' = ')
        key = key.strip()
        if key == 'pkgname':
            meta['name'] = value.strip()
        elif key == 'pkgver':
            meta['version'] = value.strip()
        elif key in ('depend', 'depends'):
            meta['depends'].append(value.strip())
        elif key == 'provides':
            meta['provides'].append(value.strip())

    return meta


def read_ipk_control(path: str) -> dict:
    """opkg 的 .ipk：ar 归档，control.tar.* 里的 control 文件。"""
    meta = {'name': None, 'version': None, 'depends': [], 'provides': []}
    try:
        with open(path, 'rb') as fh:
            data = fh.read()
    except OSError:
        return meta
    if not data.startswith(b'!<arch>\n'):
        return meta

    control = None
    pos = 8
    while pos + 60 <= len(data):
        hdr = data[pos:pos + 60]
        pos += 60
        name = hdr[:16].decode('latin1', 'replace').strip()
        raw_size = hdr[48:58].decode('latin1', 'replace').strip()
        try:
            size = int(raw_size or '0')
        except ValueError:
            break
        blob = data[pos:pos + size]
        pos += size + (size & 1)
        if not name.startswith('control.tar'):
            continue
        try:
            with tarfile.open(fileobj=io.BytesIO(blob), mode='r:*') as tar:
                for cand in ('./control', 'control'):
                    try:
                        member = tar.extractfile(cand)
                    except KeyError:
                        continue
                    if member is not None:
                        control = member.read().decode('utf-8', 'replace')
                        break
        except Exception:
            pass
        if control:
            break

    if not control:
        return meta

    for line in control.splitlines():
        if ':' not in line:
            continue
        key, _, value = line.partition(':')
        key, value = key.strip().lower(), value.strip()
        if key == 'package':
            meta['name'] = value
        elif key == 'version':
            meta['version'] = value
        elif key == 'depends':
            for dep in value.split(','):
                dep = dep.strip()
                if dep:
                    meta['depends'].append(dep)
        elif key == 'provides':
            for prov in value.split(','):
                prov = prov.strip()
                if prov:
                    meta['provides'].append(prov)

    return meta


def find_apk_tool(build: str):
    for candidate in (
        os.path.join(build, 'staging_dir/host/bin/apk'),
        os.path.join(build, 'staging_dir/host/bin/apk.static'),
    ):
        if os.access(candidate, os.X_OK):
            return candidate
    return shutil.which('apk')


STATS = {'adbdump': 0, 'pkginfo': 0, 'ipk': 0, 'none': 0}


def read_meta(path: str, apk_tool) -> dict:
    if apk_tool and path.endswith('.apk'):
        try:
            res = subprocess.run([apk_tool, 'adbdump', path],
                                 capture_output=True, text=True, errors='replace')
            if res.returncode == 0 and 'info:' in res.stdout:
                meta = parse_adbdump(res.stdout)
                if meta['name']:
                    STATS['adbdump'] += 1
                    return meta
        except OSError:
            pass
    if path.endswith('.ipk'):
        meta = read_ipk_control(path)
        if meta['name']:
            STATS['ipk'] += 1
            return meta
    meta = read_pkginfo(path)
    if meta['name']:
        STATS['pkginfo'] += 1
        return meta
    STATS['none'] += 1
    return meta


def read_installed(build: str) -> set:
    """固件里已经装了的包（.manifest），这些依赖不用再打进去。"""
    installed = set()
    for manifest in glob.glob(os.path.join(build, 'bin/targets/**/*.manifest'), recursive=True):
        try:
            with open(manifest, encoding='utf-8', errors='replace') as fh:
                for line in fh:
                    line = line.strip()
                    if not line:
                        continue
                    # 兼容 "name - version" 与 "name-version" 两种写法
                    name = line.split(' - ', 1)[0].strip() if ' - ' in line else line
                    if not name:
                        continue
                    installed.add(name)
                    m = NAME_RE.match(name)
                    if m:
                        installed.add(m.group('name'))
        except OSError:
            continue
    return installed


def build_index(build: str) -> dict:
    """包名 -> 文件路径。bin/packages 优先于 bin/targets（同名时）。"""
    index = {}
    for sub in ('bin/packages', 'bin/targets'):
        for root, _dirs, files in os.walk(os.path.join(build, sub)):
            for name in sorted(files):
                if not name.endswith(APK_EXTS):
                    continue
                path = os.path.join(root, name)
                index.setdefault(pkg_name_from_file(path), path)
    return index


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--build', default='.', help='源码/编译目录（含 bin/ 的那层）')
    ap.add_argument('--out', required=True, help='输出目录，脚本会在里面建 root/')
    ap.add_argument('--include', nargs='+', required=True, help='要打包的包名')
    ap.add_argument('--apk-tool', default=None, help='host apk 路径，默认自动找')
    ap.add_argument('--allow-missing', action='store_true', help='点名了但没编出来的包只告警')
    args = ap.parse_args()

    build = os.path.abspath(args.build)
    index = build_index(build)
    installed = read_installed(build)
    apk_tool = args.apk_tool or find_apk_tool(build)

    print('plugins: %d package files, host apk: %s' % (len(index), apk_tool or 'none'))
    print('plugins: %d packages already in the image manifest' % len(installed))
    if not index:
        print('!! no .apk/.ipk under bin/, nothing to package')
        return 0

    staged = {}      # name -> path
    versions = {}
    missing = []
    unresolved = set()
    wanted = set(args.include)
    queue = []
    queued = set()

    def locate(name):
        path = index.get(name)
        if path is not None:
            return path
        # 文件名里的版本段可能和包名对不上，退一步按解析出来的名字比
        for key, cand in index.items():
            if key == name or pkg_name_from_file(cand) == name:
                return cand
        return None

    def image_has(name, installed_set):
        """固件里装着、或者由固件里的某个包 provides（miniupnpd ← miniupnpd-nftables，
        wget-any ← wget-ssl）。这种依赖不用再打进去。"""
        if name in installed_set:
            return True
        base = name[:-4] if name.endswith('-any') else name
        return any(pkg == base or pkg.startswith(base + '-') for pkg in installed_set)

    def push(name):
        if name in staged or name in queued:
            return
        if image_has(name, installed) and name not in wanted:
            return                       # 固件里已经装了，不用重复打包
        path = locate(name)
        if path is None:
            unresolved.add(name)
            return
        queued.add(name)
        queue.append((name, path))

    for name in args.include:
        if locate(name) is None:
            missing.append(name)
            continue
        push(name)

    while queue:
        name, path = queue.pop(0)
        meta = read_meta(path, apk_tool)
        real = meta['name'] or name
        if real in staged:
            continue
        staged[real] = path
        versions[real] = meta['version'] or ''
        for dep in meta['depends']:
            dep = DEP_SPLIT.split(dep.strip().lstrip('+'), 1)[0]
            if dep:
                push(dep)
    unresolved -= set(staged)
    print('plugins: metadata read via adbdump %(adbdump)d, .PKGINFO %(pkginfo)d, '
          'ipk control %(ipk)d, unreadable %(none)d' % STATS)
    if STATS['adbdump'] == 0 and STATS['pkginfo'] == 0 and STATS['ipk'] == 0 \
            and (STATS['none'] > 0):
        print('!! no usable package metadata, dependencies were NOT resolved (seeds only)')

    out_root = os.path.join(os.path.abspath(args.out), 'root')
    pkg_dir = os.path.join(out_root, 'packages')
    if os.path.isdir(out_root):
        shutil.rmtree(out_root)
    os.makedirs(pkg_dir)

    for name in sorted(staged):
        src = staged[name]
        dst = os.path.join(pkg_dir, os.path.basename(src))
        if os.path.exists(dst):
            continue
        shutil.copy2(src, dst)

    for name in missing:
        print('!! requested but not built: %s' % name)
    for name in sorted(unresolved):
        print('plugins: dependency not built here, skipped: %s' % name)

    files = sorted(os.listdir(pkg_dir))
    total = sum(os.path.getsize(os.path.join(pkg_dir, f)) for f in files)

    lines = [
        '插件包（只含本次点名的 luci 插件及其缺失依赖）',
        '',
        '所有包文件都平铺在 packages/ 里，不再按架构/feed 分目录。',
        '',
        '安装（ImmortalWrt 25.12 默认用 apk；老版本固件用 opkg）：',
        '  apk add --allow-untrusted ./packages/*.apk',
        '  opkg install ./packages/*.ipk',
        '',
        '只装某一个（依赖已经在固件里时可以这么干）：',
        '  apk add --allow-untrusted ./packages/luci-app-openclash-*.apk',
        '',
        '这些包是按本固件的内核/ABI 编的，kmod 只能装回同一次编译的固件。',
        '',
        '共 %d 个包，%.1f MB：' % (len(files), total / 1048576.0),
    ]
    for f in files:
        name = pkg_name_from_file(f)
        ver = versions.get(name, '')
        lines.append('  %-34s %s' % (name, ver))
    with open(os.path.join(out_root, 'README.txt'), 'w', encoding='utf-8', newline='\n') as fh:
        fh.write('\n'.join(lines) + '\n')

    for f in files:
        print('plugins: %-42s %s' % (pkg_name_from_file(f), versions.get(pkg_name_from_file(f), '')))
    print('plugins: %d files, %.1f MB' % (len(files), total / 1048576.0))

    if missing and not args.allow_missing:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
