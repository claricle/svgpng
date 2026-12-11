# Embedded raster behaviour — maintainer note

`spec/raster_embedding_spec.rb` keeps its tiny synthetic fixtures inline so no
binary files or runtime image-generation dependencies are needed. It exercises
`Svgpng.render` with a 2×1 output canvas and a 1×1 `<image>`; the unused output
pixel must stay transparent. Set `SVGPNG_TEST_NATIVE_LIBRARY` to an explicitly
built native library to run it. Without that variable all six examples skip.

## Observed behaviour

| Input | Public result |
| --- | --- |
| 1×1 red data: JPEG | Rendered as RGBA `[254, 0, 0, 255]` (lossy red) |
| 1×1 red data: GIF | Rendered as RGBA `[255, 0, 0, 255]` |
| 1×1 red lossless data: WebP | Rendered as RGBA `[255, 0, 0, 255]` |
| data: SVG containing a red rectangle | Rendered as RGBA `[255, 0, 0, 255]` |
| data: PNG with base64 payload `!` | Typed `Svgpng::InputError`; a subsequent valid PNG renders |
| PNG with IHDR dimensions 2,147,483,647×2,147,483,647 and one pixel of IDAT | Ignored: transparent output, no public warning or typed error |

Successful renders in the table return an empty public warnings array. The huge
header fixture has valid chunk CRCs and is under 100 bytes, but its compressed
payload is deliberately inconsistent with its dimensions. Its result establishes
only current handling of this malformed input, not safety for a valid large
raster or a bound on decoder memory. Output canvas limits do not establish limits
on embedded image decoding.

Verified locally on arm64-darwin with native source and `vendor/manifest.yml`
identical to commit `0a3403beacd58cbca2b4a47714c1c9cff6c4f79a`. The local build used
Rust 1.99.1; its library SHA-256 was
`9bef21cd2d22e321fa598ae83f39c032d8303e8005eb9dc077cab96211d5dd5f`.
This is a local observation, not a platform qualification claim.

## Fixture generation

JPEG, GIF and WebP are original synthetic images generated with Pillow 13.0.0.
The following reproduces the base64 strings in `raster_data` (Pillow is only
needed for regeneration, not to run the specs):

```python
import base64
import io
from PIL import Image

for fmt, options in [
    ("JPEG", {"quality": 100, "subsampling": 0, "optimize": True}),
    ("GIF", {}),
    ("WEBP", {"lossless": True}),
]:
    output = io.BytesIO()
    Image.new("RGB", (1, 1), (255, 0, 0)).save(output, fmt, **options)
    print(fmt, base64.b64encode(output.getvalue()).decode())
```

The nested SVG is literal markup in the spec. The PNG helper builds signature,
IHDR, IDAT and IEND chunks with Ruby's Zlib and computes each CRC. Its default
1×1 dimensions provide a valid red PNG control; the huge-header example changes
only the IHDR dimensions and matching CRC, retaining the same one-pixel IDAT.

## Follow-ups

- Define and enforce a decoded raster size/memory limit before allocation,
  including per-image and aggregate limits. Specify the typed error and add
  boundary tests with valid rasters; this characterization adds no limit.
- Evaluate PNG model use for fixture construction and validation, including
  deliberately inconsistent header/payload cases. The current spec uses a small
  local chunk builder and the existing native rendering pixel helper; it adds
  no PNG model dependency.

Run the new spec and the existing adjacent native integration specs with:

```sh
SVGPNG_TEST_NATIVE_LIBRARY=/absolute/path/to/svgpng.dylib \
  bundle exec rspec spec/raster_embedding_spec.rb spec/renderer_integration_spec.rb
```

Rechecked on 2026-12-11 at `1dcddfbc16c2c832b742f2a55ee447f1b6d9142d`,
using the local library identified above: `check.rb` with
`SVGPNG_TEST_NATIVE_LIBRARY` set passed all six raster examples (zero pending)
and RuboCop. Running the command above with `spec/svgpng/golden_spec.rb` added
passed 21 examples with zero failures and zero pending. Without the variable,
`check.rb` reported six pending examples and no failures, as intended.

CI coverage gap: `scripts/native/qualify.sh` runs only
`spec/svgpng/golden_spec.rb`; adding this raster spec is a separate follow-up.

The Linux qualification failure in [PR #24's run 48793773812](https://github.com/claricle/svgpng/actions/runs/48793773812/job/150013568053)
is `ValueError: zlib: downloaded archive SHA-256 mismatch` in
`scripts/native/build.py:47`, before any specs run. In that run both Darwin jobs
and assemble were cancelled. The same Linux qualification job
[passed on main at fe861898](https://github.com/claricle/svgpng/actions/runs/48798814575/job/150031374748),
so this is not recorded as a confirmed base CI failure. A fresh local download
also matched the pinned zlib SHA-256; the CI mismatch was not reproduced locally.
The build script and vendor pins are unchanged by this card. The zlib fallback source is out of scope;
it is tracked on its own card, and the existing digest must remain enforced.
