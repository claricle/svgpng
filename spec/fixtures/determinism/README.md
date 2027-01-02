# Cross-platform text acceptance

These SVGs exercise multilingual glyph selection, proportional advances,
anchored text, mixed-size spans, fractional coordinates and rotated text.
Every OS compares against the same `expected.json`, including exact PNG
SHA-256 values, input hashes, dimensions and the renderer's font manifest.
Unexpected font substitutions fail before a receipt is written.

`fonts.json` pins the **DejaVu Sans 2.37 Book** face (`DejaVuSans.ttf`) by
SHA-256. `fontist.json` selects the Fontist version, formula family and exact
filename. The same mapping applies to Linux, macOS and Windows. The font is
freely licensed under the Bitstream Vera license, with DejaVu changes in the
public domain and the additional Arev notices supplied in the upstream
distribution. Fontist downloads the [upstream 2.37 archive](https://github.com/dejavu-fonts/dejavu-fonts/releases/tag/version_2_37);
no font binary is committed here. FontManifest rejects different bytes even
if an upstream formula or a cached installation changes.

## Run

Install the pinned optional dependency with a separate inline bundle.
This handles the overlapping executables in Fontist's Lutaml dependencies.

```sh
ruby spec/fixtures/determinism/install_fontist.rb
python3 scripts/native/build.py arm64-darwin --work tmp/determinism-build --output tmp/determinism-native
export FONTIST_PATH="$PWD/tmp/determinism-fontist"
export SVGPNG_TEST_NATIVE_LIBRARY="$PWD/tmp/determinism-native/svgpng.dylib"
SVGPNG_FONTIST=1 bundle exec rspec spec/cross_platform_determinism_spec.rb
```

Use `x86_64-linux` / `.so` or `x64-mingw-ucrt` / `.dll` on those hosts.
The native builder needs Rust 1.85.0 (through rustup), CMake, Ninja and a C
compiler, as in the existing golden workflow. Its work directory must be new.
Fontist needs network access on a cold cache. The workflow caches its directory
by OS, architecture and both font manifest files; cache hits still verify bytes.

The network examples use the existing `:fontist` opt-in. Once enabled, missing
Fontist, download failures, missing native libraries and digest mismatches all
fail; none are skipped. The child renderer escapes Bundler only to load the
pinned optional Fontist gem. It uses this checkout's Ruby code and the explicitly
selected native build. Ordinary checks always verify the committed input hashes.

## Regenerate deliberately

With the same environment and native build, run outside Bundler:

```sh
ruby -Ilib spec/fixtures/determinism/render.rb spec/fixtures/determinism/expected.json
```

Never edit the generated JSON by hand. Review any changed input or output hash,
then rerun acceptance on all three runners. Ordinary specs write only a temporary
receipt (and, optionally, `SVGPNG_DETERMINISM_REPORT`); they never update expected
digests. CI uploads actual receipts and native build provenance for comparison.
For a separate tagged receipt, pass `srgb` or an RGB ICC file path after the
output filename, e.g. `ruby -Ilib spec/fixtures/determinism/render.rb tmp/actual.json srgb`.
The receipt records `profile.color_profile_sha256` and never the file path.
Omitting that argument keeps the committed untagged receipt unchanged.

The separate lane/1020-01 receipt builder is not merged at the time this corpus
is added, so this test-only entry point supplies the small acceptance receipt.
