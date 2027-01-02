# frozen_string_literal: true

require "spec_helper"
require_relative "../../bench/check_budgets"

RSpec.describe Rasterize do
  let(:fixtures) { described_class::BUDGETS.transform_values(&:dup) }
  let(:summary) { { "schema" => described_class::SCHEMA, "fixtures" => fixtures } }
  let(:path) { "alpha.svg" }

  it "resolves every pinned path and digest against the golden corpus" do
    pins = described_class.entries.transform_values { |entry| entry.fetch("svg_sha256") }
    expect(pins).to eq(described_class::BUDGETS.transform_values { |limits| limits.fetch("sha256") })
    expect(pins).not_to be_empty
  end

  it "rejects changed pins before starting any workers" do
    stub_const("Rasterize::BUDGETS", { path => { "sha256" => "0" * 64 } })
    expect(SvgpngBench).not_to receive(:subprocess)
    expect { described_class.run(library: __FILE__) }.to raise_error(/SHA-256 mismatch/)
  end

  it "uses nearest rank for the 95th percentile" do
    expect(SvgpngBench.p95((1..20).to_a.reverse)).to eq(19)
    expect(SvgpngBench.p95([3, 2, 1])).to eq(3)
  end

  it "accepts a JSON round trip exactly at all ceilings" do
    expect(described_class.violations(JSON.parse(JSON.generate(summary)))).to be_empty
  end

  it "reports every overrun with its path and metric" do
    metrics = %w[median_wall_seconds p95_wall_seconds max_rss_bytes median_ruby_allocations]
    metrics.each { |metric| fixtures.fetch(path)[metric] *= 1.01 }
    messages = metrics.map { |metric| start_with("#{path} #{metric}:") }
    expect(described_class.violations(summary)).to match_array(messages)
  end

  it "rejects missing fixtures and metrics" do
    fixtures.fetch(path).delete("max_rss_bytes")
    expect { described_class.violations(summary) }.to raise_error(KeyError, /max_rss_bytes/)
    fixtures.delete(path)
    expect { described_class.violations(summary) }.to raise_error(KeyError, /alpha.svg/)
  end

  it "rejects invalid measurements" do
    [nil, "0.5", 0, -1, Float::INFINITY, Float::NAN].each do |value|
      fixtures.fetch(path)["median_wall_seconds"] = value
      expect { described_class.violations(summary) }.to raise_error(ArgumentError, /median_wall_seconds/)
    end
  end

  it "rejects an incompatible schema or input" do
    expect { described_class.violations(summary.merge("schema" => "v0")) }.to raise_error(ArgumentError, /schema/)
    fixtures.fetch(path)["sha256"] = "0" * 64
    expect { described_class.violations(summary) }.to raise_error(ArgumentError, /SHA-256 mismatch/)
  end

  it "measures pinned renders in native workers", if: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY", nil) do
    report = described_class.run(library: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"), iterations: 3)
    expect(report.fetch("fixtures").keys).to match_array(fixtures.keys)
    report.fetch("fixtures").each_value do |metrics|
      expect(metrics.fetch("p95_wall_seconds")).to be >= metrics.fetch("median_wall_seconds")
      expect(metrics.fetch("median_ruby_allocations")).to be_positive
      expect(metrics.fetch("max_rss_bytes")).to be_positive
    end
  end
end
