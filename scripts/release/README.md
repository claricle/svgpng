# Publishing the qualified SVGPNG 0.1.3 set

Run `.github/workflows/release.yml` on `main` with `dry_run: true` first.
This verifies qualification run 51900712994 and artifact 17894212307, then
checks the fixed approved manifest and all eight immutable gem files using
`Svgpng::ReleaseSet`. No build or version change occurs. The source tree is
2eebcb4710beb474591a44738f862d221eb3809a.
Qualification includes all seven native builds, package assembly, platform
installation checks, and Ruby 4.0 and 4.1 installation with the declared Fiddle dependency.
The artifact expires on 2027-01-09; expiry is a failure, never a
reason to rebuild or select a different artifact automatically.

For the authorized release, dispatch with `dry_run: false`. RubyGems must have
a Trusted Publisher for owner `claricle`, repository `svgpng`, workflow
`release.yml`, with environment empty. Only the publishing job requests an OIDC
token. Missing publisher authentication blocks publication; no API key secret
is needed. This workflow creates no tag or GitHub Release.

Publication stops on the first failure. A retry skips an already published gem
only after its downloaded bytes match the approved local bytes. Each new push
is followed by the same byte comparison. A conflicting remote gem fails the
release. After publication, complete the documented clean native-selection,
render, unsupported-platform shell, and downstream PNGConform checks before
claiming consumer acceptance.
