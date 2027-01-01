#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# build.sh: builds the Ctrl apk repository from the latest GitHub release of every public
# VoidedKN0X/<App>Ctrl-Linux app, signs it, and (with --publish) puts it on the gh-pages branch,
# which GitHub Pages serves at https://voidedkn0x.github.io/ctrl-apk/.
#
#   ./build.sh                 build what's new (a package is only built once per version)
#   ./build.sh --publish       build what's new, then publish
#   ./build.sh --rebuild NAME  build NAME (e.g. filesctrl) again, also when its version exists
#
# Every package also installs the app's AppStream metainfo (data/com.vknxworks.<App>Ctrl.metainfo.xml
# from the release, or from the app repository for releases made before it shipped one), with its
# <releases> refreshed from the GitHub releases up to the packaged version. From all of them the
# ctrl-appstream package is made: the AppStream catalog of the repository (with <pkgname> and
# icons), which GNOME Software reads to list the Ctrl apps that aren't installed yet.
#
# Runs on an x86_64 Linux PC without root: the packages are made by abuild inside an Alpine
# root (in ~/.cache/ctrl-apk/alpine, set up on the first run) under bubblewrap. The apps
# themselves aren't built here: each package holds the app's released aarch64 build.
# Signing key: ~/.config/ctrl-apk/keys/<name>.rsa (private, never in this repo) and its
# public half keys/<name>.rsa.pub.
#
# GitHub Actions runs it too (.github/workflows/publish.yml), with CTRL_APK_CACHE (the published
# site goes in its site/ folder first) and CTRL_APK_KEYDIR (a throwaway key; a separate job puts
# the repository key's signatures in its place).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
CACHE=${CTRL_APK_CACHE:-$HOME/.cache/ctrl-apk}
ROOT=$CACHE/alpine
WORK=$CACHE/work
SITE=$CACHE/site
KEYDIR=${CTRL_APK_KEYDIR:-$HOME/.config/ctrl-apk/keys}
KEY=$(cd "$KEYDIR" && ls *.rsa | head -1)
OWNER=VoidedKN0X
PAGES_URL=https://voidedkn0x.github.io/ctrl-apk

PUBLISH=0 REBUILD=""
while [ $# -gt 0 ]; do
    case $1 in
        --publish) PUBLISH=1 ;;
        --rebuild) REBUILD="$REBUILD ${2:?}"; shift ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done

# ------------------------------------------------------------------ the apps

# App (repo <App>Ctrl-Linux) and its package name.
APPS_ALL="Ad Arr Ask Auth Bin Camera Chat Clock Cord Crafty Date Doc Files Flux Frigate Gallery Home Immich
Jelly Lijn Link Lumen Mail Maps Memo Navi Ntfy Paper Print Prox Recorder Reel Ride Seerr Send
Sky Sum Synapse Tapo True Tube Vault Wrt"
APPS=${CTRL_APPS:-$APPS_ALL}
# Apps that left the series: their packages are taken out of the repository at the next publish.
REMOVED_PKGS=""
pkgname_of() {
    case $1 in
        Camera) echo camctrl ;;   # Alpine already has a different package called cameractrl
        *) echo "$1ctrl" | tr A-Z a-z ;;
    esac
}

# What an app needs besides the libraries its programs link to (those are found by scanelf):
# plugins, services and helpers that are loaded or started at run time.
runtime_deps() {
    local base="gnome-keyring"
    case $1 in
        Arr|Immich) echo "$base gst-plugins-good" ;;
        Auth) echo "$base libcamera-ipa" ;;
        Camera) echo "$base libcamera-ipa gst-plugins-base gst-plugins-good gst-plugins-bad" ;;
        Chat) echo "$base gst-plugins-good gst-plugins-bad" ;;
        Clock) echo "$base gst-plugins-base gst-plugins-good wireplumber feedbackd" ;;
        Cord) echo "$base gst-plugins-good gst-libav" ;;
        Date) echo "$base evolution-data-server" ;;
        Files) echo "$base gvfs gvfs-dav gvfs-mtp glycin-loaders-all gst-plugins-base gst-plugins-good" ;;  # gvfs-smb (22 MB with Samba) is optional: the server form says how to add it
        Frigate) echo "$base gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav gst-plugins-rs-gtk4" ;;
        Gallery) echo "$base glycin-loaders-all gst-plugins-base gst-plugins-good gst-plugins-rs-gtk4 gst-libav" ;;
        Jelly) echo "$base gst-plugins-good gst-plugins-bad gst-libav gst-plugins-rs-gtk4" ;;
        Lijn|Sky) echo "$base geoclue" ;;
        Link) echo "$base wl-clipboard" ;;
        Lumen) echo "$base gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly" ;;
        Maps) echo "$base geoclue" ;;  # espeak-ng (18 MB) is optional: Settings says how to add a voice
        Memo) echo "$base gst-plugins-base gst-plugins-good" ;;
        Navi) echo "$base gst-plugins-base gst-plugins-good gst-libav" ;;
        Paper) echo "$base gst-plugins-good gst-plugins-bad gst-plugin-pipewire" ;;
        Print) echo "$base gst-plugins-base gst-plugins-good gst-plugins-rs-gtk4 gst-plugin-pipewire gst-libav" ;;
        Recorder) echo "$base gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav gst-plugin-pipewire" ;;
        Reel) echo "$base gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav gst-plugins-rs-gtk4" ;;
        Ride) echo "$base gst-plugins-base" ;;
        Tapo) echo "$base gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav gst-plugins-rs-gtk4" ;;  # the cameras' live picture (as FrigateCtrl)
        Tube) echo "$base gst-plugins-good gst-plugins-bad gst-libav gst-plugins-rs-gtk4 gst-plugins-rs-dav1d" ;;
        *) echo "$base" ;;
    esac
}

# Extra package() lines for the apps that ship more than a program, an app-grid entry and an icon.
# $1 app; runs inside the APKBUILD's package(), in the unpacked release folder.
extra_package() {
    case $1 in
        Chat) cat <<'EOF'
	mkdir -p "$pkgdir"/usr/share/chatctrl "$pkgdir"/opt/chatctrl
	cp -R element-call "$pkgdir"/usr/share/chatctrl/element-call
	zstd -dc chatctrl-webkit-aarch64.tar.zst | tar -xf - -C "$pkgdir"/opt/chatctrl --no-same-owner
	install -Dm644 -t "$pkgdir"/usr/share/licenses/$pkgname licenses/*
EOF
        ;;
        Clock) cat <<'EOF'
	install -Dm755 wake/clockctrl-wake "$pkgdir"/usr/libexec/clockctrl-wake
	sed -e 's#@STATE@#/home/%i/.local/state/clockctrl#' -e 's#^Unit=clockctrl-wake.service#Unit=clockctrl-wake@%i.service#' \
		-e 's#^Wants=clockctrl-wake.service#Wants=clockctrl-wake@%i.service#' \
		-e 's#^\# next alarm. Installed by install.sh.*#\# next alarm. From the clockctrl package: one instance per user, clockctrl-wake@USER.path.#' \
		-e '/^\# Installed by install.sh/d' -e '/removed by install.sh/d' \
		wake/clockctrl-wake.path.in > clockctrl-wake@.path
	sed -e 's#^ExecStart=.*#ExecStart=/usr/libexec/clockctrl-wake --user %i#' wake/clockctrl-wake.service.in > clockctrl-wake@.service
	install -Dm644 -t "$pkgdir"/usr/lib/systemd/system clockctrl-wake@.path clockctrl-wake@.service
	install -Dm644 wake/clockctrl.tmpfiles "$pkgdir"/usr/lib/tmpfiles.d/clockctrl.conf
	install -Dm755 clockctrl-login "$pkgdir"/usr/bin/clockctrl-login
	install -Dm644 -t "$pkgdir"/usr/lib/systemd/user login/clockctrl-login.service
	install -Dm644 -t "$pkgdir"/usr/lib/systemd/user/gnome-session@phrog.target.d login/clockctrl.conf
EOF
        ;;
        Flux) cat <<'EOF'
	install -Dm755 fluxctrl-call "$pkgdir"/usr/bin/fluxctrl-call
	install -Dm644 -t "$pkgdir"/usr/share/licenses/$pkgname licenses/*
EOF
        ;;
        Link) cat <<'EOF'
	install -Dm755 "$startdir"/linkctrl-firewall "$pkgdir"/usr/bin/linkctrl-firewall
EOF
        ;;
        Lumen) cat <<'EOF'
	install -Dm644 -t "$pkgdir"/usr/share/lumenctrl/models models/*
EOF
        ;;
        Ntfy) cat <<'EOF'
	install -Dm755 ntfyctrld "$pkgdir"/usr/bin/ntfyctrld
	sed 's#^ExecStart=.*#ExecStart=/usr/bin/ntfyctrld#' ntfyctrl.service > ntfyctrl.service.pkg
	install -Dm644 ntfyctrl.service.pkg "$pkgdir"/usr/lib/systemd/user/ntfyctrl.service
EOF
        ;;
        Recorder) cat <<'EOF'
	install -Dm644 LICENSE-whisper.cpp "$pkgdir"/usr/share/licenses/$pkgname/LICENSE-whisper.cpp
EOF
        ;;
        Send) cat <<'EOF'
	install -Dm755 "$startdir"/sendctrl-firewall "$pkgdir"/usr/bin/sendctrl-firewall
EOF
        ;;
    esac
}

# apk install scripts (only ClockCtrl's wake helper has any).
install_scripts() {
    [ "$1" = Clock ] || return 0
    cat > "$2/$3.post-install" <<'EOF'
#!/bin/sh
# Switch on ClockCtrl's wake helper (wakes the phone from suspend for alarms) for every person
# with a home in /home. It only reads the time ClockCtrl writes to ~/.local/state/clockctrl/wake-at.
# A preset names the instances too: postmarketOS applies presets to newly installed units after
# this script, and without one it would switch the helper straight off again.
users=$(getent passwd | while IFS=: read -r u _ uid _ _ home _; do
	[ "$uid" -ge 1000 ] && [ "$uid" -lt 60000 ] && [ "$home" = "/home/$u" ] && printf '%s ' "$u"
done)
[ -n "$users" ] || exit 0
mkdir -p /etc/systemd/system-preset
printf '# Written by the clockctrl package: its wake helper for these people.\nenable clockctrl-wake@.path %s\n' "$users" > /etc/systemd/system-preset/80-clockctrl-wake.preset
[ -d /run/systemd/system ] || exit 0
systemctl daemon-reload 2>/dev/null
# The folders in which the next alarms are handed to the login screen (at every start systemd makes them itself).
systemd-tmpfiles --create clockctrl.conf >/dev/null 2>&1 || true
for u in $users; do
	systemctl enable --now "clockctrl-wake@$u.path" >/dev/null 2>&1 || true
	# In an update the old one is still running, and it doesn't know the new file yet.
	systemctl restart "clockctrl-wake@$u.path" >/dev/null 2>&1 || true
done
exit 0
EOF
    cat > "$2/$3.pre-deinstall" <<'EOF'
#!/bin/sh
[ -d /run/systemd/system ] || exit 0
for f in /etc/systemd/system/paths.target.wants/clockctrl-wake@*.path; do
	[ -e "$f" ] || continue
	systemctl disable --now "$(basename "$f")" >/dev/null 2>&1 || true
done
systemctl stop clockctrl-wakeup.timer 2>/dev/null || true
rm -f /etc/systemd/system-preset/80-clockctrl-wake.preset
rm -rf /run/clockctrl
# The one at the login screen, when nobody has logged in yet (it puts the volume back and ends).
pkill -x clockctrl-login 2>/dev/null || true
exit 0
EOF
    cp "$2/$3.post-install" "$2/$3.post-upgrade"
    echo "install=\"\$pkgname.post-install \$pkgname.post-upgrade \$pkgname.pre-deinstall\""
}

# ------------------------------------------------------------------ the build root

in_alpine() {
    bwrap --unshare-user --uid 0 --gid 0 --bind "$ROOT" / --dev /dev --proc /proc --tmpfs /tmp \
        --ro-bind /etc/resolv.conf /etc/resolv.conf --bind "$WORK" /work --bind "$SITE" /site \
        --ro-bind "$KEYDIR" /keys \
        --setenv PATH /usr/sbin:/usr/bin:/sbin:/bin --setenv HOME /root --setenv CARCH aarch64 \
        --setenv TAR_OPTIONS --no-same-owner --setenv PACKAGER "VKNXWorks <noreply@github.com>" \
        --setenv PACKAGER_PRIVKEY "/keys/$KEY" --chdir /work /bin/sh -c "$*"
}

setup_root() {
    [ -x "$ROOT/usr/bin/abuild" ] && return 0
    echo "== Setting up the Alpine build root"
    local mirror=https://dl-cdn.alpinelinux.org/alpine/edge/releases/x86_64 v
    v=$(curl -fsS $mirror/latest-releases.yaml | sed -n 's/^ *file: \(alpine-minirootfs-.*\)/\1/p' | head -1)
    mkdir -p "$ROOT"
    curl -fsS -o "$CACHE/$v" "$mirror/$v"
    (cd "$CACHE" && curl -fsS "$mirror/$v.sha256" | sha256sum -c -)
    tar -xzf "$CACHE/$v" -C "$ROOT" && rm "$CACHE/$v"
    printf 'https://dl-cdn.alpinelinux.org/alpine/edge/main\nhttps://dl-cdn.alpinelinux.org/alpine/edge/community\n' > "$ROOT/etc/apk/repositories"
    mkdir -p "$WORK" "$SITE"
    # No install scripts: they only add the abuild group and busybox links (the root already has
    # them), and apk can't run them under bubblewrap on GitHub's Ubuntu runners.
    in_alpine 'apk add -q --no-scripts abuild pax-utils zstd tar'
}
# What went wrong with the metainfo or the catalog. The apps are published all the same (a release
# must not wait for its description), but the run ends with an error that says so: a warning in the
# log of a green run is read by nobody.
PROBLEMS=""
problem() { echo "PROBLEM: $1" >&2; [ -z "${GITHUB_OUTPUT:-}" ] || echo "::warning title=Publishing::$1"; PROBLEMS="$PROBLEMS${PROBLEMS:+; }$1"; }

# appstreamcli (validate, compose) for the metainfo and the catalog: Alpine's in the build root, or
# this machine's when Alpine's can't be installed (edge is sometimes mid-rebuild). Without either,
# metainfo is packaged unchecked and the published catalog package is kept as it is: a problem.
# No install scripts, as for the other tools. vips-jxl: compose reads the icons with libvips and
# doesn't start without its JPEG XL part, which the package doesn't ask for.
AS_IN_ROOT=0 AS_OK=1 AS_PNG=""
ensure_appstream() {
    if in_alpine 'apk add -U -q --no-scripts appstream appstream-compose vips-jxl && appstreamcli compose --help >/dev/null' >"$WORK/appstream-install.log" 2>&1; then
        AS_IN_ROOT=1 AS_PNG=--image-format=png
    elif command -v appstreamcli >/dev/null && appstreamcli compose --help >/dev/null 2>&1; then
        echo "(Alpine's appstreamcli can't be installed now; using this machine's)"
        # newer composers write JPEG XL icons unless told otherwise; older ones only know PNG
        ! appstreamcli compose --help 2>&1 | grep -q -- --image-format || AS_PNG=--image-format=png
    else
        AS_OK=0
        cat "$WORK/appstream-install.log" >&2
        problem "appstreamcli can't be installed: metainfo not checked, app catalog not updated"
    fi
}
# asc DIR ARGS: appstreamcli ARGS, run in $WORK/DIR (relative paths only)
asc() {
    local dir=$1; shift
    if [ "$AS_IN_ROOT" = 1 ]; then in_alpine "cd /work/$dir && appstreamcli $*"; else (cd "$WORK/$dir" && eval "appstreamcli $*"); fi
}

# ------------------------------------------------------------------ build

mkdir -p "$WORK" "$SITE/aarch64"
setup_root
ensure_appstream
cp "$KEYDIR/$KEY.pub" "$ROOT/etc/apk/keys/"   # separate cp: on the PC both have the same name
cp "$HERE"/keys/*.rsa.pub "$ROOT/etc/apk/keys/"
cp "$HERE"/keys/*.rsa.pub "$SITE/"

built=0
for app in $APPS; do
    repo=${app}Ctrl-Linux
    pkg=$(pkgname_of "$app")
    [ -n "$pkg" ] || { echo "${app}Ctrl: no package name yet, skipped" >&2; continue; }
    tag=$(gh release view -R "$OWNER/$repo" --json tagName -q .tagName) || { echo "$repo: no release, skipped" >&2; continue; }
    ver=${tag#v}
    # The release's tag, the program name and the description end up in the APKBUILD, which abuild
    # runs as shell code with the signing key at hand: only plain values may get there.
    [[ $ver =~ ^[0-9][0-9a-z._]*$ ]] || { echo "$repo: odd release tag '$tag', skipped" >&2; continue; }
    rel=0
    [ ! -f "$HERE/pkgrel.conf" ] || rel=$(awk -v p="$pkg" -v v="$ver" '$1==p && $2==v {print $3}' "$HERE/pkgrel.conf" | tail -1)
    rel=${rel:-0}
    apkfile="$SITE/aarch64/$pkg-$ver-r$rel.apk"
    if [ -f "$apkfile" ] && [[ " $REBUILD " != *" $pkg "* ]]; then continue; fi

    echo "== $pkg $ver-r$rel"
    d=$WORK/$pkg
    rm -rf "$d" && mkdir -p "$d"
    tgz=$repo-$ver-aarch64-alpine.tar.gz
    gh release download "$tag" -R "$OWNER/$repo" -p "$tgz" -p "$tgz.sha256" -D "$d"
    (cd "$d" && [ "$(cut -d' ' -f1 "$tgz.sha256")" = "$(sha256sum "$tgz" | cut -d' ' -f1)" ]) || { echo "$pkg: checksum mismatch" >&2; exit 1; }
    rm "$d/$tgz.sha256"
    # A release made by GitHub Actions must carry its build attestation: built from the app's
    # repository (-R) by the shared release workflow of this repository (--signer-workflow).
    # Releases made on the PC have none.
    if [ "$(gh release view "$tag" -R "$OWNER/$repo" --json author -q .author.login)" = "github-actions[bot]" ]; then
        gh attestation verify "$d/$tgz" -R "$OWNER/$repo" \
            --signer-workflow "$OWNER/ctrl-apk/.github/workflows/app-release.yml" >/dev/null || { echo "$pkg: build attestation doesn't verify" >&2; exit 1; }
        echo "$tgz: build attestation verified"
    fi
    case $app in Link) cp "$HERE/extras/linkctrl-firewall" "$d/" ;; Send) cp "$HERE/extras/sendctrl-firewall" "$d/" ;; esac

    # AppStream metainfo: from the release, else from the app repository; releases refreshed.
    mi=com.vknxworks.${app}Ctrl.metainfo.xml
    if tar -tzf "$d/$tgz" | grep -qx "$repo-$ver-aarch64-alpine/$mi"; then
        tar -xzOf "$d/$tgz" "$repo-$ver-aarch64-alpine/$mi" > "$d/$mi"
    else
        gh api -H "Accept: application/vnd.github.raw" "repos/$OWNER/$repo/contents/data/$mi" > "$d/$mi" 2>/dev/null || rm -f "$d/$mi"
    fi
    if [ -s "$d/$mi" ]; then
        gh api "repos/$OWNER/$repo/releases?per_page=100" | python3 -I "$HERE/appstream.py" releases "$d/$mi" "$ver" "https://github.com/$OWNER/$repo"
        [ "$AS_OK" = 0 ] || asc "$pkg" validate --no-net --no-color "$mi" ">/dev/null" || { asc "$pkg" validate --no-net --no-color "$mi" || true; problem "$pkg $ver: metainfo not valid"; }
    else
        rm -f "$d/$mi"; echo "$pkg: no AppStream metainfo" >&2
    fi

    # The libraries the programs link to, minus the ones the package brings itself.
    mkdir -p "$d/scan" && tar -xzf "$d/$tgz" -C "$d/scan" --no-same-owner
    if [ "$app" = Chat ]; then
        mkdir -p "$d/scan/webkit" && zstd -qdc "$d/scan/$repo-$ver-aarch64-alpine/chatctrl-webkit-aarch64.tar.zst" | tar -xf - -C "$d/scan/webkit"
    fi
    sodeps=$(in_alpine "cd /work/$pkg/scan && scanelf -RBnq . | awk '{print \$1}' | tr ',' '\n' | grep . | sort -u > needed; { echo '#'; scanelf -RBSq . | awk '{print \$1}'; find . -type f -name '*.so*' -exec basename {} \\; ; } | grep . | sort -u > own; grep -vxFf own needed | sed 's/^/so:/' | tr '\n' ' '")
    rm -rf "$d/scan"

    main=$(tar -tzf "$d/$tgz" | grep -E "/com\.vknxworks\.${app}Ctrl\.desktop$" | head -1)
    bin=$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' <(tar -xzOf "$d/$tgz" "$main") | head -1)
    desc=$(sed -n 's/^Comment=//p' <(tar -xzOf "$d/$tgz" "$main") | head -1 | tr -d '"$`\\')
    [[ $bin =~ ^[a-z0-9][a-z0-9._-]*$ ]] || { echo "$pkg: odd program name '$bin' in the release" >&2; exit 1; }
    scripts=$(install_scripts "$app" "$d" "$pkg")
    {
        cat <<EOF
# Generated by ctrl-apk/build.sh from the ${app}Ctrl for Linux $ver release.
pkgname=$pkg
pkgver=$ver
pkgrel=$rel
pkgdesc="${app}Ctrl: $desc"
url="https://github.com/$OWNER/$repo"
arch="aarch64"
license="GPL-3.0-only"
depends="ctrl-appstream $(runtime_deps "$app") $sodeps"
options="!check !strip !tracedeps !fhs"
$scripts
source="$tgz"
builddir="\$srcdir/$repo-$ver-aarch64-alpine"
package() {
	install -Dm755 $bin "\$pkgdir"/usr/bin/$bin
	for f in com.vknxworks.*.desktop; do
		sed "s#^Exec=$bin#Exec=/usr/bin/$bin#; s#^TryExec=$bin#TryExec=/usr/bin/$bin#" "\$f" > "\$f.pkg"
		install -Dm644 "\$f.pkg" "\$pkgdir"/usr/share/applications/"\$f"
	done
	install -Dm644 com.vknxworks.${app}Ctrl.png "\$pkgdir"/usr/share/icons/hicolor/256x256/apps/com.vknxworks.${app}Ctrl.png
	install -Dm644 LICENSE "\$pkgdir"/usr/share/licenses/\$pkgname/LICENSE
EOF
        [ ! -e "$d/$mi" ] || echo "	install -Dm644 \"\$startdir\"/$mi \"\$pkgdir\"/usr/share/metainfo/$mi"
        extra_package "$app"
        echo "}"
        echo "sha512sums=\"$(cd "$d" && sha512sum "$tgz")"
        for s in "$d"/*.post-install "$d"/*.post-upgrade "$d"/*.pre-deinstall "$d"/*-firewall "$d"/*.metainfo.xml; do
            [ -e "$s" ] && (cd "$d" && sha512sum "$(basename "$s")")
        done
        echo "\""
    } > "$d/APKBUILD"
    # local files go in source= too
    extra=""; for s in "$d"/*.post-install "$d"/*.post-upgrade "$d"/*.pre-deinstall "$d"/*-firewall "$d"/*.metainfo.xml; do [ ! -e "$s" ] || extra="$extra $(basename "$s")"; done
    [ -z "$extra" ] || sed -i "s#^source=\"$tgz\"#source=\"$tgz$extra\"#" "$d/APKBUILD"
    in_alpine "cd /work/$pkg && abuild -F -d -P /work/out >/dev/null 2>abuild.log || { tail -20 abuild.log; exit 1; }"
    rm -f "$SITE/aarch64/$pkg"-[0-9]*.apk
    mv "$WORK/out/work/aarch64/$pkg-$ver-r$rel.apk" "$SITE/aarch64/"
    rm -rf "$WORK/out" "$d"
    built=$((built + 1))
done

# ------------------------------------------------------------------ the AppStream catalog
for p in $REMOVED_PKGS; do
    for f in "$SITE/aarch64/$p"-[0-9]*.apk; do
        [ -e "$f" ] || continue
        rm -f "$f"; built=$((built + 1))   # a removal is a change to publish too
    done
done

# ctrl-appstream: the catalog of every app in the repository, made by appstreamcli compose from the
# packages' own metainfo, desktop entries and icons, with <pkgname> added. It installs to
# /usr/share/swcatalog (xml/ctrl-apk.xml.gz, icons/ctrl-apk/<size>/), where GNOME Software reads it;
# its apk plugin then installs the app's package. A new version only when the catalog changed.
as=$WORK/appstream
rm -rf "$as" && mkdir -p "$as/units"
if [ "$AS_OK" = 1 ]; then
pairs=""
for f in "$SITE"/aarch64/*.apk; do
    p=$(basename "$f" | sed -E 's/-[0-9][^-]*-r[0-9]+\.apk$//')
    [ "$p" = ctrl-appstream ] && continue
    mkdir -p "$as/units/$p"
    tar -xzf "$f" -C "$as/units/$p" --no-same-owner --wildcards 'usr/share/metainfo/*' 'usr/share/applications/*' 'usr/share/icons/*' 2>/dev/null || true
    for m in "$as/units/$p"/usr/share/metainfo/*.metainfo.xml; do
        [ -e "$m" ] && pairs="$pairs $(basename "$m" .metainfo.xml)=$p"
    done
done
cat_xml=$as/out/usr/share/swcatalog/xml/ctrl-apk.xml
cat_ok=1
asc appstream compose --no-color --no-net --origin=ctrl-apk $AS_PNG --result-root=out --hints-dir=hints "units/*" ">compose.log 2>&1" &&
    gunzip -f "$cat_xml.gz" && python3 -I "$HERE/appstream.py" pkgnames "$cat_xml" ctrl-apk $pairs || cat_ok=0
# Every app has to be in it, with its icons: compose leaves out what it can't read.
for q in $pairs; do
    [ "$cat_ok" = 1 ] || break
    grep -q "<id>${q%%=*}</id>" "$cat_xml" && [ -s "$as/out/usr/share/swcatalog/icons/ctrl-apk/64x64/${q%%=*}.png" ] &&
        [ -s "$as/out/usr/share/swcatalog/icons/ctrl-apk/128x128/${q%%=*}.png" ] || { echo "${q#*=}: missing in the catalog, or without icon" >&2; cat_ok=0; }
done
if [ "$cat_ok" = 0 ]; then
    cat "$as/compose.log" >&2 || true
    problem "the app catalog can't be made: the published one stays"
else
grep -c '<component ' "$cat_xml" | xargs -I{} echo "== AppStream catalog: {} apps"
grep -E '^ *[EW]:' "$as/compose.log" >&2 || true   # compose's errors and warnings, if any
# Compared with the catalog in the published package (so it also works on a fresh CI machine).
catsum() { (zcat -f "$1/xml/ctrl-apk.xml"*; cd "$1" && find icons -type f | sort | xargs sha256sum) | sha256sum | cut -c1-64; }
sum=$(catsum "$as/out/usr/share/swcatalog")
old=$(ls "$SITE"/aarch64/ctrl-appstream-*.apk 2>/dev/null | head -1 || true)
oldsum=""
if [ -n "$old" ]; then
    mkdir -p "$as/old" && tar -xzf "$old" -C "$as/old" --no-same-owner usr 2>/dev/null || true
    [ ! -d "$as/old/usr/share/swcatalog" ] || oldsum=$(catsum "$as/old/usr/share/swcatalog")
fi
# apk 3 fetches "noarch" packages from a noarch/ folder this repository doesn't have: an old
# noarch catalog package is rebuilt as aarch64 even when the catalog itself didn't change.
oldnoarch=0
[ -z "$old" ] || ! tar -xzOf "$old" .PKGINFO 2>/dev/null | grep -q '^arch = noarch' || oldnoarch=1
if [ "$oldsum" != "$sum" ] || [ "$oldnoarch" = 1 ]; then
    gzip -9n "$cat_xml"
    tar -czf "$as/ctrl-appstream.tar.gz" -C "$as/out/usr/share" swcatalog
    av=$(date -u +%Y%m%d) ar=0
    if [ -n "$old" ] && [[ $(basename "$old") == ctrl-appstream-$av-r* ]]; then
        ar=$(( $(basename "$old" .apk | sed 's/.*-r//') + 1 ))
    fi
    mkdir -p "$as/pkg" && mv "$as/ctrl-appstream.tar.gz" "$as/pkg/"
    cat > "$as/pkg/APKBUILD" <<EOF
# Generated by ctrl-apk/build.sh: the AppStream catalog of the Ctrl apk repository.
pkgname=ctrl-appstream
pkgver=$av
pkgrel=$ar
pkgdesc="AppStream catalog of the Ctrl apps, so GNOME Software lists them"
url="https://github.com/$OWNER/ctrl-apk"
arch="aarch64"
license="CC0-1.0"
options="!check !strip !tracedeps"
source="ctrl-appstream.tar.gz"
package() {
	mkdir -p "\$pkgdir"/usr/share
	cp -R "\$srcdir"/swcatalog "\$pkgdir"/usr/share/
	find "\$pkgdir" -type d -exec chmod 755 {} +
	find "\$pkgdir" -type f -exec chmod 644 {} +
}
sha512sums="$(cd "$as/pkg" && sha512sum ctrl-appstream.tar.gz)"
EOF
    in_alpine "cd /work/appstream/pkg && CARCH=aarch64 abuild -F -d -P /work/out >/dev/null 2>abuild.log || { tail -20 abuild.log; exit 1; }"
    rm -f "$SITE"/aarch64/ctrl-appstream-*.apk
    mv "$WORK"/out/appstream/aarch64/ctrl-appstream-$av-r$ar.apk "$SITE/aarch64/"
    rm -rf "$WORK/out"
    echo "== ctrl-appstream $av-r$ar"
    built=$((built + 1))
fi
fi
fi
rm -rf "$as"

# The index, signed; rebuilt every run so it always matches the folder.
in_alpine "cd /site/aarch64 && rm -f APKINDEX.tar.gz && apk index -q --no-warnings -d 'Ctrl apps for postmarketOS' -o APKINDEX.tar.gz *.apk && abuild-sign -q -k /keys/$KEY -p $KEY.pub APKINDEX.tar.gz"
echo "== $built package(s) built; $(ls "$SITE"/aarch64/*.apk | wc -l) in the repository"
[ -z "${GITHUB_OUTPUT:-}" ] || { echo "built=$built"; echo "problems=$PROBLEMS"; } >> "$GITHUB_OUTPUT"
# On GitHub the workflow's last job ends the run with an error, after publishing; here this script does.
finish() { [ -z "$PROBLEMS" ] || [ -n "${GITHUB_OUTPUT:-}" ] || { echo "== Done, but: $PROBLEMS" >&2; exit 3; }; exit 0; }

[ "$PUBLISH" = 1 ] || finish

# ------------------------------------------------------------------ publish
# gh-pages holds only the current files (one commit, replaced every time), so the repository's
# history doesn't grow with every old package.
echo "== Publishing to $PAGES_URL"
pub=$CACHE/publish
rm -rf "$pub" && mkdir -p "$pub"
cp -R "$SITE"/. "$pub"/
cp "$HERE/site/index.html" "$pub/" 2>/dev/null || true
touch "$pub/.nojekyll"
(
    cd "$pub"
    git init -q -b gh-pages
    git add -A
    git commit -qm "Ctrl apk repository, $(date -u +%Y-%m-%d)"
    git push -qf "https://github.com/$OWNER/ctrl-apk.git" gh-pages
)
rm -rf "$pub"
echo "== Published"
finish
