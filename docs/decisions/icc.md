# ICC conversion policy

Status: proposal for maintainer decision. This card documents and tests the
current behaviour; it does not approve or implement a colour-policy change.

## Current contract

The [PNG byte profile](svg-to-png.md#png-byte-profile) treats rendered channels
as sRGB sample values without a gamma or colour-profile transform. The encoder
emits only `IHDR`, `IDAT` and `IEND`, with no ancillary chunks. In the current
native path, resvg delegates embedded PNG decoding to
`tiny_skia::Pixmap::decode_png`; an embedded `iCCP` profile does not transform
the raster samples before compositing.

“Untagged sRGB” describes our sample-value convention, not an embedded declaration
or a guarantee of identical appearance in every viewer. A raster authored in a
different colour space can therefore render with the wrong apparent colours.
This policy does not disable SVG filter colour-interpolation semantics.

PNG defines `iCCP` for an embedded ICC profile, `sRGB` for an explicit sRGB
declaration and `gAMA` for image gamma. Tagging output and converting input are
separate choices. See the [PNG colour-space chunks specification](https://www.w3.org/TR/png-3/#11colourspace).

## Options

| Option | Behaviour | Golden impact | Native dependencies |
| --- | --- | --- | --- |
| A. Keep untagged sRGB | Continue ignoring embedded raster profiles/gamma for conversion; emit only the existing three chunk types. | No pixel, PNG byte or digest changes. | None added. |
| B. Emit an `sRGB` chunk | Keep existing sample values and input handling; add a fixed rendering-intent declaration to every output. This does not correct non-sRGB source rasters. | Every successful PNG gains bytes and needs a new digest and chunk expectation; decoded pixels stay the same. Viewers may display it differently. | Existing libpng can write the chunk; no new library is needed. |
| C. Honour embedded raster colour metadata | Convert profiled PNG rasters to the renderer's sRGB working samples before premultiplication/compositing, using a colour-management library such as Little CMS in the native closure. Interpret `gAMA` and relevant chromaticities when no higher-precedence profile applies. | Profiled/gamma-tagged cases can change pixels and compressed bytes. With the recommended explicit sRGB output declaration, every successful PNG changes bytes, even where pixels do not change. | A pinned colour-management library, its licence and build configuration, and decoder integration on every native target. |

For B, pin the intent byte and chunk position in the contract and tests; do not
copy a source raster's profile onto the composited SVG. For C, explicitly tagged
sRGB output is preferable, but maintainers could choose untagged output: then
only affected renders necessarily change bytes. Input colour management alone
does not imply that every golden pixel changes.

## Recommendation

Choose A for the current release line. Preserve the existing byte contract and
make the limitation visible with a regression spec. Do not silently add an
`sRGB` chunk as a metadata-only fix: it breaks byte identity without addressing
the source-profile problem.

If colour fidelity becomes a requirement, approve C as a separate, versioned
change, with explicit sRGB output. Before implementation, decide profile
precedence, untagged-input assumptions, rendering intent, black-point
compensation, malformed/unsupported-profile errors, profile size/complexity
limits, and the treatment of gamma-only input. Bound decompression and parsing
of untrusted profiles. Decide separately whether JPEG and other raster formats
join the scope; this spec establishes only embedded PNG behaviour.

Little CMS is a candidate, not an approved dependency or version. Pin and
checksum the chosen source and licence, build it privately into the native
closure (no host-library or host-profile discovery), and record it in dependency
and artifact provenance. Recheck exported symbols and system dependencies.
Fix transform precision, rounding and optimisation settings, and verify exact
bytes across every qualification target: adding colour management does not
itself establish deterministic conversion. Its [RGB profile API](https://www.littlecms.com/LittleCMS2.18%20API.pdf)
accepts a white point, primaries and three tone curves; these must be explicit
inputs rather than machine defaults.

## Version and golden migration

A needs no runtime version bump or golden regeneration for this documentation
and spec change. B or C changes the promised output and must not ship as a patch
release: recommend a new minor line while the gem is pre-1.0 (currently 0.1.2),
or a major release after 1.0. The maintainer must approve the exact version and
compatibility policy before implementation. No new public option is approved
here; an opt-in policy would still need an explicit API and version decision.

For B or C, first revise the byte contract and record the approved policy in
release notes. Regenerate golden PNGs and manifest hashes with
`bundle exec rake svgpng:update_goldens`, supplying the compatibility and build
environment required by [the golden update procedure](../goldens.md), never by
hand. Review pixel differences separately from chunk-only
differences, add profiled and gamma-tagged inputs, and qualify the new native
closure and complete golden corpus on all qualification targets. Keep the
previous release's evidence intact; do not relabel its checksums as new evidence.
Publication remains a separate, maintainer-driven step.

## Current-behaviour regression

`spec/icc_policy_spec.rb` skips unless `SVGPNG_TEST_NATIVE_LIBRARY` points to an
explicit local native build. It constructs two identical one-pixel PNGs, with
and without an `iCCP` chunk, and embeds each as an SVG data URI. It validates
input chunk CRCs and compressed profile content, then checks that the native
output preserves `[64, 128, 192, 255]`, equals the untagged output byte-for-byte,
and contains only `IHDR`, `IDAT`, `IEND`. Checking samples prevents a blank or
failed image decode from satisfying the comparison.

The inline fixture is a 568-byte ICC v4 RGB display profile generated with
Little CMS 2.19: D65 white, sRGB primaries, and linear (gamma 1.0) tone curves.
It is synthetic test data, with the generated “No copyright, use freely” tag.
It is deliberately not an sRGB transfer curve: a relative-colorimetric Little
CMS conversion to sRGB maps its `[64, 128, 192]` samples to `[137, 188, 225]`.
Little CMS is used only to generate/validate this fixture; running the spec
requires neither it nor a new gem dependency.

To regenerate the profile, compile and run the following with Little CMS 2.19
(`cc profile.c $(pkg-config --cflags --libs lcms2) -o profile && ./profile`):

```c
#include <lcms2.h>
int main(void) {
    cmsCIExyY white = {0.3127, 0.3290, 1.0};
    cmsCIExyYTRIPLE primaries = {
        {0.64, 0.33, 1.0}, {0.30, 0.60, 1.0}, {0.15, 0.06, 1.0}
    };
    cmsToneCurve *gamma = cmsBuildGamma(NULL, 1.0);
    cmsToneCurve *curves[3] = {gamma, gamma, gamma};
    cmsHPROFILE profile = cmsCreateRGBProfile(&white, &primaries, curves);
    cmsSaveProfileToFile(profile, "linear-rgb.icc");
    cmsCloseProfile(profile);
    cmsFreeToneCurve(gamma);
}
```

Normalise the header date and emit the inline Base64 with this command; retain
the generated profile bytes rather than hand-editing them. The fixture was
generated on macOS (ICC platform header `APPL`).

```sh
ruby -e 'b = File.binread("linear-rgb.icc"); b[24, 12] = [2026, 1, 1, 0, 0, 0].pack("n6"); puts [b].pack("m0").scan(/.{1,76}/)'
```

Run the focused spec in both modes:

```sh
bundle exec rspec spec/icc_policy_spec.rb
SVGPNG_TEST_NATIVE_LIBRARY=/absolute/path/to/svgpng.dylib bundle exec rspec spec/icc_policy_spec.rb
```
