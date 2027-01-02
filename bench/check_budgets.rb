# frozen_string_literal: true

require_relative "rasterize"

# Reject incomplete reports as well as over-budget measurements.
module Rasterize
  module_function

  def violations(summary)
    raise ArgumentError, "Unexpected benchmark schema" unless summary.fetch("schema") == SCHEMA

    fixtures = summary.fetch("fixtures")
    BUDGETS.flat_map do |path, limits|
      metrics = fixtures.fetch(path)
      raise ArgumentError, "SHA-256 mismatch: #{path}" unless metrics.fetch("sha256") == limits.fetch("sha256")

      check_metrics(path, metrics, limits)
    end
  end

  def check_metrics(path, metrics, limits)
    [*SvgpngBench::METRICS, "p95_wall_seconds"].filter_map do |key|
      value = metrics.fetch(key)
      limit = limits.fetch(key)
      unless value.is_a?(Numeric) && value.finite? && value.positive?
        raise ArgumentError, "Invalid #{path} #{key}: #{value.inspect}"
      end

      "#{path} #{key}: #{value} > #{limit}" if value > limit
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby bench/check_budgets.rb SUMMARY.json" unless ARGV.one?

  failures = Rasterize.violations(JSON.parse(File.read(ARGV.first)))
  exit if failures.empty?

  # The override accepts over-budget values only; invalid reports still raise above.
  abort failures.join("\n") unless ENV["SVGPNG_PERF_BUDGET_OVERRIDE"] == "true"

  warn "Budgets exceeded, accepted by perf-budget-override:", failures
end
