#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# appstream.py: AppStream helpers for build.sh (Python standard library only).
#
#   appstream.py releases METAINFO VERSION REPO_URL < releases.json
#       Rewrites the <releases> block of METAINFO from the app's GitHub releases (the JSON of
#       `gh api repos/OWNER/REPO/releases`), keeping only versions up to VERSION, so the
#       packaged metainfo always lists exactly the releases up to the packaged one, with notes.
#   appstream.py pkgnames CATALOG.xml ORIGIN ID=PKG...
#       Adds <pkgname> to each component of an appstreamcli compose catalog, which is how
#       GNOME Software's apk plugin finds the package of an app that isn't installed, and the
#       origin to <components> (compose leaves it out), which GNOME Software needs to find the
#       cached icons in icons/ORIGIN/<size>/.
import json
import re
import sys
from xml.sax.saxutils import escape


def vkey(v):
    return [int(x) if x.isdigit() else x for x in re.split(r'[.\-_]', v)]


def notes(body):
    """Release notes from a release body: the '**Fixed:** ...', '**New:** ...' lines."""
    out = []
    for line in (body or '').splitlines():
        m = re.match(r'^\s*\*\*(Fixed|New|Changed|Added|Removed|Security|Improved)[^*]*\*\*:?\s*(.+)', line)
        if not m:
            continue
        text = m.group(2)
        text = re.sub(r'\[([^\]]+)\]\([^)]+\)', r'\1', text)
        text = text.replace('**', '').replace('`', '').strip()
        text = re.sub(r'\bhttps?://', '', text)   # AppStream allows no web address in a description
        if text:
            out.append(text[0].upper() + text[1:])
    return out


def releases_block(rels, maxver, repo_url, indent='  '):
    rows = []
    first = None
    for r in rels:
        if r.get('draft') or r.get('prerelease') or r.get('pre'):
            continue
        v = r['tag_name' if 'tag_name' in r else 'tag'].lstrip('v')
        if maxver and vkey(v) > vkey(maxver):
            continue
        date = (r.get('published_at') or r.get('date') or '')[:10]
        rows.append((v, date, notes(r.get('body'))))
    rows.sort(key=lambda x: vkey(x[0]), reverse=True)
    if rows:
        first = rows[-1][0]
    i2, i3, i4 = indent * 2, indent * 3, indent * 4
    lines = [f'{indent}<releases>']
    for v, date, ns in rows:
        lines.append(f'{i2}<release version="{v}" date="{date}">')
        if not ns and v == first:
            ns = ['First release.']
        if ns:
            lines.append(f'{i3}<description>')
            for n in ns:
                lines.append(f'{i4}<p>{escape(n)}</p>')
            lines.append(f'{i3}</description>')
        lines.append(f'{i3}<url type="details">{escape(repo_url)}/releases/tag/v{v}</url>')
        lines.append(f'{i2}</release>')
    lines.append(f'{indent}</releases>')
    return '\n'.join(lines)


def cmd_releases(path, maxver, repo_url):
    rels = json.load(sys.stdin)
    xml = open(path, encoding='utf-8').read()
    block = releases_block(rels, maxver, repo_url)
    if re.search(r'<releases>.*?</releases>|<releases\s*/>', xml, re.S):
        xml = re.sub(r'[ \t]*<releases>.*?</releases>|[ \t]*<releases\s*/>', lambda _m: block, xml, count=1, flags=re.S)
    else:
        xml = xml.replace('</component>', block + '\n</component>')
    open(path, 'w', encoding='utf-8').write(xml)


def cmd_pkgnames(path, origin, pairs):
    m = dict(p.split('=', 1) for p in pairs)
    xml = open(path, encoding='utf-8').read()
    xml = re.sub(r'<components\b(?![^>]*\borigin=)', f'<components origin="{escape(origin)}"', xml, count=1)

    def add(mt):
        comp = mt.group(0)
        idm = re.search(r'<id>([^<]+)</id>', comp)
        pkg = m.get(idm.group(1).removesuffix('.desktop')) if idm else None
        if not pkg or '<pkgname>' in comp:
            return comp
        return comp.replace(idm.group(0), f'{idm.group(0)}\n    <pkgname>{pkg}</pkgname>', 1)

    xml = re.sub(r'<component\b.*?</component>', add, xml, flags=re.S)
    open(path, 'w', encoding='utf-8').write(xml)


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == 'releases':
        cmd_releases(sys.argv[2], sys.argv[3], sys.argv[4])
    elif len(sys.argv) >= 4 and sys.argv[1] == 'pkgnames':
        cmd_pkgnames(sys.argv[2], sys.argv[3], sys.argv[4:])
    else:
        sys.exit(__doc__ or 'usage: see the comment at the top')
