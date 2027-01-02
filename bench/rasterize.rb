# frozen_string_literal: true

require "yaml"
require_relative "../spec/support/bench"

# Use paths as stable trend keys even when goldens are reordered.
module Rasterize
  SCHEMA = "svgpng.rasterize.v1"
  BUDGETS = YAML.safe_load_file(File.join(__dir__, "budgets.yml")).freeze

  module_function

  def default_goldens
    manifest = GoldenCorpus.manifest
    GoldenCorpus.verify_inputs!(manifest)
    defaults = manifest.fetch("fixtures").select { |entry| entry.fetch("profile").empty? && entry.key?("png") }
    defaults.group_by { |entry| entry.fetch("svg") }
  end

  def entries
    by_path = default_goldens
    BUDGETS.to_h do |path, pin|
      matches = by_path.fetch(path)
      raise "Expected one default golden for #{path}" unless matches.one?
      raise "SHA-256 mismatch: #{path}" unless matches.first.fetch("svg_sha256") == pin.fetch("sha256")

      [path, matches.first]
    end
  end

  def run(library:, iterations: 20)
    raise ArgumentError, "iterations must be positive" unless iterations.is_a?(Integer) && iterations.positive?

    library = File.realpath(library)
    fixtures = entries.transform_values do |entry|
      metrics = SvgpngBench.subprocess(entry.merge("warmup" => true), iterations, library)
      metrics.merge("sha256" => entry.fetch("svg_sha256"))
    end
    SvgpngBench.summary(library, iterations, fixtures).merge("schema" => SCHEMA, "project" => "svgpng")
  end
end

if $PROGRAM_NAME == __FILE__
  summary = Rasterize.run(library: ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"), iterations: Integer(ARGV.fetch(0, "20")))
  puts JSON.pretty_generate(summary)
end
