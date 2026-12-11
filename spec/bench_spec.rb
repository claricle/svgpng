# frozen_string_literal: true

require "spec_helper"
require_relative "support/bench"

RSpec.describe SvgpngBench do
  let(:metrics) { { "median_wall_seconds" => 1.0, "max_rss_bytes" => 1000, "median_ruby_allocations" => 100 } }
  let(:measurement) { { "target" => "arm64-darwin", "fixtures" => { "0:alpha.svg" => metrics.dup } } }
  let(:baselines) { { "arm64-darwin" => { "0:alpha.svg" => metrics.dup } } }

  def compare
    described_class.compare(measurement, baselines, tolerance: 0.25).fetch("0:alpha.svg")
  end

  it "passes at the tolerance boundary" do
    baselines
    measurement["fixtures"]["0:alpha.svg"]["median_wall_seconds"] = 1.25
    expect(compare).to eq("status" => "pass", "metrics" => [])
  end

  %w[median_wall_seconds max_rss_bytes median_ruby_allocations].each do |metric|
    it "reports a #{metric} regression" do
      baselines
      measurement["fixtures"]["0:alpha.svg"][metric] *= 1.26
      expect(compare).to eq("status" => "regression", "metrics" => [metric])
    end
  end

  it "only reports when the target has no baseline" do
    expect(described_class.compare(measurement, { "x86_64-linux" => baselines.values.first }))
      .to eq("0:alpha.svg" => { "status" => "missing_baseline" })
  end

  it "only reports when the fixture has no baseline" do
    expect(described_class.compare(measurement, { "arm64-darwin" => {} }))
      .to eq("0:alpha.svg" => { "status" => "missing_baseline" })
  end

  it "requires an explicit valid tolerance when a baseline exists" do
    [nil, -0.1, Float::NAN, Float::INFINITY].each do |tolerance|
      expect { described_class.compare(measurement, baselines, tolerance: tolerance) }.to raise_error(ArgumentError)
    end
  end

  it "computes odd and even sample medians" do
    expect(described_class.median([8, 1, 2])).to eq(2)
    expect(described_class.median([8, 1, 2, 4])).to eq(3)
  end

  it "rejects invalid iteration counts before rendering" do
    [0, -1, 1.5].each do |iterations|
      expect { described_class.run(iterations: iterations, library: "unused") }.to raise_error(ArgumentError)
    end
  end

  it "measures every corpus entry in isolated native subprocesses", if: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY", nil) do
    result = described_class.run(iterations: 2, library: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"))
    expect(result.fetch("fixtures").length).to eq(GoldenCorpus.manifest.fetch("fixtures").length)
    result.fetch("fixtures").each_value do |values|
      described_class::METRICS.each { |metric| expect(values.fetch(metric)).to be > 0 }
    end
  end
end
