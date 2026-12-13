# frozen_string_literal: true

require_relative "../spec/support/bench"

namespace :svgpng do
  # Example: SVGPNG_TEST_NATIVE_LIBRARY=/path/svgpng.dylib bundle exec rake 'svgpng:bench[5]'
  # Optional SVGPNG_BENCH_BASELINE is a JSON file keyed by target then fixture ID.
  # SVGPNG_BENCH_TOLERANCE is an explicit fractional increase, e.g. 0.1 for 10%.
  desc "Measure corpus renders as JSON (iterations defaults to 5; optional baseline/tolerance via ENV)"
  task :bench, [:iterations] do |_task, args|
    measurement = SvgpngBench.run(iterations: Integer(args.fetch(:iterations, "5")),
                                  library: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"))
    baselines = ENV["SVGPNG_BENCH_BASELINE"] ? JSON.parse(File.read(ENV.fetch("SVGPNG_BENCH_BASELINE"))) : {}
    tolerance = Float(ENV.fetch("SVGPNG_BENCH_TOLERANCE")) if ENV["SVGPNG_BENCH_TOLERANCE"]
    comparison = SvgpngBench.compare(measurement, baselines, tolerance: tolerance)
    puts JSON.pretty_generate(measurement.merge("comparison" => comparison))
    abort "Render benchmark regression" if comparison.values.any? { |result| result.fetch("status") == "regression" }
  end
end
