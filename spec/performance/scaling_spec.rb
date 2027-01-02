# frozen_string_literal: true

require "spec_helper"
require_relative "../support/bench"

RSpec.describe "rasterization scaling", if: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY", nil) do
  def measure(side, body)
    source = %(<svg xmlns="http://www.w3.org/2000/svg" width="#{side}" height="#{side}">#{body}</svg>)
    entry = { "source" => source, "profile" => {}, "warmup" => true }
    SvgpngBench.subprocess(entry, 5, File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY")))
  end

  def long_path(segments)
    points = Array.new(segments) { |i| "L#{i % 256} #{(i / 256 * 4) + (i % 2)}" }
    %(<path d="M0 2#{points.join}" fill="none" stroke="blue"/>)
  end

  # Quadrupling work should stay well below quadratic growth (16x).
  # Allow for scheduler noise and a fresh Ruby heap in each subprocess.
  def expect_bounded_growth(small, large)
    { "median_wall_seconds" => 9, "median_ruby_allocations" => 2, "max_rss_bytes" => 4 }.each do |metric, factor|
      expect(large.fetch(metric)).to be < small.fetch(metric) * factor
    end
  end

  it "bounds growth from N to 4N line segments on a fixed canvas" do
    segments = 4096
    expect_bounded_growth(measure(256, long_path(segments)), measure(256, long_path(4 * segments)))
  end

  it "bounds growth when doubling both dimensions of a filled canvas" do
    body = '<rect width="100%" height="100%" fill="blue"/>'
    expect_bounded_growth(measure(1024, body), measure(2048, body))
  end
end
