# Ctrl apps for postmarketOS (apk repository)

**The Ctrl series' Linux phone apps as signed apk packages, so you install and update them with `apk` like any other app.**

The packages hold the same aarch64 builds as each app's GitHub release (`VoidedKN0X/<App>Ctrl-Linux`), installed system-wide in `/usr`. `apk upgrade` (or GNOME Software's update page) then keeps them up to date together with the rest of the system.

For postmarketOS / Alpine edge on 64-bit ARM phones (aarch64), with Phosh.

## Add the repository to your phone

Once, in a terminal on the phone:

```sh
# 1. Trust the repository's signing key
sudo wget -O /etc/apk/keys/ctrl-apk-20261215.rsa.pub https://voidedkn0x.github.io/ctrl-apk/ctrl-apk-20261215.rsa.pub
# 2. Add the repository
echo "https://voidedkn0x.github.io/ctrl-apk" | sudo tee -a /etc/apk/repositories
# 3. Read it
sudo apk update
```

Check the key before trusting it: its SHA-256 is
`507006e1249ebca038d0ce6562b9aba120b4163e2dd911d864280a8d43cdf86f`
(`sha256sum /etc/apk/keys/ctrl-apk-20261215.rsa.pub`), the same as [`keys/ctrl-apk-20261215.rsa.pub`](keys/ctrl-apk-20261215.rsa.pub) in this repository.

## Install, update and remove apps

```sh
sudo apk add filesctrl docctrl clockctrl   # install
sudo apk upgrade                           # update everything, Ctrl apps included
sudo apk del docctrl                       # remove (your settings and data stay in your home folder)
apk search -d ctrl                         # list the Ctrl apps
```

Every app's package name is its name in lower case: `adctrl`, `arrctrl`, `askctrl`, `authctrl`, `binctrl`, `camctrl` (CameraCtrl), `chatctrl`, `clockctrl`, `cordctrl`, `craftyctrl`, `datectrl`, `docctrl`, `filesctrl`, `fluxctrl`, `frigatectrl`, `galleryctrl`, `homectrl`, `immichctrl`, `jellyctrl`, `lijnctrl`, `linkctrl`, `lumenctrl`, `mailctrl`, `mapsctrl`, `memoctrl`, `navictrl`, `ntfyctrl`, `paperctrl`, `printctrl`, `proxctrl`, `recorderctrl`, `reelctrl`, `ridectrl`, `seerrctrl`, `sendctrl`, `skyctrl`, `sumctrl`, `synapsectrl`, `tapoctrl`, `truectrl`, `tubectrl`, `vaultctrl`, `wrtctrl`. The one exception is CameraCtrl, whose package is `camctrl`, because Alpine already has a different package called `cameractrl`.

Each package depends on exactly what its app needs: the libraries its programs link to (found when the package is built) and the plugins and services it uses at run time (GStreamer plugins, gvfs backends, the keyring), so `apk add` brings in anything that's missing.

## In GNOME Software

Every package installs its app's AppStream metadata (`/usr/share/metainfo/com.vknxworks.<App>Ctrl.metainfo.xml`): GNOME Software shows the installed Ctrl apps with their summary, description, feature list, icon, categories, licence, links, release notes, and that they are made for phone screens and touch.

To see the Ctrl apps you haven't installed yet in GNOME Software too (search, categories, Install button), install the repository's catalog once:

```sh
sudo apk add ctrl-appstream
```

It comes along automatically with the first Ctrl app you install, and is kept up to date with `apk upgrade`. It holds the catalog of every app in this repository (`/usr/share/swcatalog/xml/ctrl-apk.xml.gz`) and their icons (`/usr/share/swcatalog/icons/ctrl-apk/`), nothing else. GNOME Software may need a restart (or a log out and in) before it shows new apps.

## What some packages add

- **chatctrl** puts its call engine (WebKitGTK with WebRTC) in `/opt/chatctrl/webkit` and Element Call in `/usr/share/chatctrl`.
- **clockctrl** switches on its wake helper for every person with a home in `/home`: `clockctrl-wake@<user>.path` wakes the phone from suspend for the next alarm. It only reads the time ClockCtrl writes to `~/.local/state/clockctrl/wake-at`. Off: `sudo systemctl disable --now clockctrl-wake@$USER.path`.
- **ntfyctrl** brings the `ntfyctrl.service` user service; NtfyCtrl's own switch turns starting at login on or off.
- **linkctrl** brings `sudo linkctrl-firewall open | close` for KDE Connect's ports (1714–1764).
- **sendctrl** brings `sudo sendctrl-firewall open PORT | close` for a LocalSend port other than 53317 (which postmarketOS opens already).

## Moving from install.sh

Apps installed with an app's `install.sh` live in `~/.local`. After installing the package, remove that copy so the app is there once, for example for FilesCtrl:

```sh
rm -f ~/.local/bin/filesctrl ~/.local/share/applications/com.vknxworks.FilesCtrl*.desktop ~/.local/share/icons/hicolor/256x256/apps/com.vknxworks.FilesCtrl.png
```

Your settings and data (`~/.config/<app>`, `~/.local/share/<app>`, the keyring) stay. An app's "Run in the background" switch writes its autostart entry again with the new path the next time you turn it off and on.

## How it is built

**Built by GitHub, not on a personal computer.** [The publish workflow](.github/workflows/publish.yml) runs on GitHub Actions right after every app release (the app's release workflow starts it) and runs `build.sh`: for every app it takes the latest GitHub release, checks its SHA-256 and, for releases built by GitHub Actions, the release's [build attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations), and packages it with `abuild` inside an Alpine build root. That job has no secrets: it signs with a throwaway key. A separate job that runs no code from this repository (only Alpine's `abuild-sign` and `apk`) replaces those signatures with the repository key's, which is kept as an encrypted GitHub secret, and checks every package and the index against the public key with `apk verify`. A third job attests the packages and puts them on the `gh-pages` branch, which GitHub Pages serves. Nothing is built when no app has a new release.

Each app's AppStream metainfo comes from its release (or its repository, `data/`), with the release notes refreshed from its GitHub releases by `appstream.py` and checked with `appstreamcli validate`. `appstreamcli compose` then makes the catalog in `ctrl-appstream` from all packages. `appstreamcli` runs in the Alpine build root, or on the build machine when Alpine edge can't install it (then that machine needs `appstream` with compose support; `appstream.py` needs Python 3).

The apps are built from source by GitHub Actions in their own repositories, with [`app-tests.yml`](.github/workflows/app-tests.yml) (on every push and pull request) and [`app-release.yml`](.github/workflows/app-release.yml) (when the version in `Cargo.toml` goes up), which every app's `ci.yml` calls.

**Check a download.** `gh attestation verify <package>.apk -R VoidedKN0X/ctrl-apk` proves a package was made by this repository's workflow. The workflows are checked with [zizmor](https://docs.zizmor.sh/), each job gets only the permissions it needs, and every action is pinned to a commit.

`build.sh` still runs on a PC too (x86_64 Linux, no root, Alpine root under bubblewrap; `--publish` pushes to `gh-pages`), with the key in `~/.config/ctrl-apk/keys/`.

## Security

Found a security problem? Please don't open a public issue: [report it privately](https://github.com/VoidedKN0X/ctrl-apk/security/advisories/new). [SECURITY.md](SECURITY.md) says what counts and how the repository is protected.

## Support the project

The Ctrl apk repository is free and open source. If it's useful to you, you can support development on [GitHub Sponsors](https://github.com/sponsors/VoidedKN0X). Bugs and ideas are welcome in the [issue tracker](https://github.com/VoidedKN0X/ctrl-apk/issues). Starring the repo helps too.

## License

GPL-3.0. Every app keeps its own licence, shipped in `/usr/share/licenses/<package>/`.
