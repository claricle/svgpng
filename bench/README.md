# Rasterization trends

Point `SVGPNG_TEST_NATIVE_LIBRARY` at the renderer built for the golden specs.
From the checkout root, run

```sh
bundle exec ruby bench/rasterize.rb > summary.json
bundle exec ruby bench/check_budgets.rb summary.json
bundle exec rspec spec/performance
```

The optional first argument to `rasterize.rb` sets the measured render count
(default 20). Each path in `budgets.yml` selects a successful default-profile
golden under `spec/fixtures/svg_to_png`. The runner verifies the corpus and
the independent SVG pins before starting a fresh Ruby process per path.

The `svgpng.rasterize.v1` JSON object extends the existing Rake benchmark
report. It records `schema`, `project`, `target`, `ruby`, `library_sha256`,
`iterations` and a `fixtures` object keyed by relative SVG path. Each value
contains the input `sha256` and four measurements.

* `median_wall_seconds` and `p95_wall_seconds` measure monotonic elapsed time
  for complete SVG-to-PNG renders. P95 uses nearest rank.
* `median_ruby_allocations` counts Ruby objects per render.
* `max_rss_bytes` measures the process peak including Ruby startup, input
  setup, one warmup render and all measured renders. Time and allocations
  exclude setup and warmup.

The checker exits nonzero for invalid or missing measurements, pin mismatches
and values above the inclusive ceilings. Compare runs on the same target and
Ruby version. The initial ceilings allow headroom for runner variability.
