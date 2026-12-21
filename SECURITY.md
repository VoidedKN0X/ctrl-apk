# Security policy

Thank you for helping keep the Ctrl apk repository and the Ctrl apps safe.

## Reporting a problem

**Please don't report security problems in a public issue.** Report them privately instead:

- **A problem with this repository** (the publish workflow, the shared test and release workflows, the package checks, the signing, the landing page): go to the [Security tab](https://github.com/VoidedKN0X/ctrl-apk/security) of this repo and click **Report a vulnerability**.
- **A problem in one of the apps:** use the **Security** tab of that app's repo (`VoidedKN0X/<App>Ctrl-Linux`) instead.

Describe what you found and how to reproduce it. Only the maintainer can see the report. I'll reply as soon as I can, work on a fix, and credit you if you'd like.

## Supported versions

Only the repository as it is served now (`https://voidedkn0x.github.io/ctrl-apk`) and the workflows on `main` get fixes.

## What counts

- A way to get a package into the repository that doesn't hold an app's own released build, or that is made from a release whose SHA-256 or build attestation doesn't match
- A way to publish a package or an index that isn't signed with the repository key, or to make `apk` accept one
- The repository signing key leaking through a workflow or its logs
- A package's install or upgrade scripts doing more than the README says under "What some packages add"
- A way for an app's own build code to reach secrets or a token that can write, through the shared `app-tests.yml` or `app-release.yml`
- Anything on the landing page that could send people to the wrong repository or the wrong key

## How the repository is protected

The packages are built by GitHub Actions, not on a personal computer. The job that builds has no secrets and signs with a throwaway key. A separate job that runs no code from this repository replaces those signatures with the repository key's, which is kept as an encrypted GitHub secret, and checks every package and the index against the public key with `apk verify`. A third job attests the packages (`gh attestation verify <package>.apk -R VoidedKN0X/ctrl-apk`) and puts them on the `gh-pages` branch.

The repository key is `ctrl-apk-20261215.rsa.pub`. Its SHA-256 is:

```
507006e1249ebca038d0ce6562b9aba120b4163e2dd911d864280a8d43cdf86f
```

The workflows are checked with zizmor, every action is pinned to a commit, each job gets only the permissions it needs, and release tags and the `main` branch are protected.
