# frozen_string_literal: true

require_relative "../bench/rasterize"

# Example: SVGPNG_TEST_NATIVE_LIBRARY=/path/svgpng.dylib bundle exec rake bench
desc "Write the pinned rasterization summary (SVGPNG_BENCH_OUTPUT, default tmp/bench-summary.json)"
task :bench, [:iterations] do |_task, args|
  output = ENV.fetch("SVGPNG_BENCH_OUTPUT", "tmp/bench-summary.json")
  summary = Rasterize.run(library: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"),
                          iterations: Integer(args.fetch(:iterations, "20")))
  mkdir_p File.dirname(output), verbose: false
  File.write(output, "#{JSON.pretty_generate(summary)}\n")
  puts "Wrote #{output}"
end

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
