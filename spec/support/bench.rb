# frozen_string_literal: true

require_relative "golden_corpus"

# Developer-only measurements. Each fixture gets a fresh process; RSS includes
# Ruby startup and input setup, while time/allocations cover only render calls.
module SvgpngBench # rubocop:disable Metrics/ModuleLength -- Self-contained comparator and subprocess harness.
  METRICS = %w[median_wall_seconds max_rss_bytes median_ruby_allocations].freeze

  module_function

  # Baselines are { target => { fixture_id => metrics } }. Tolerance is a
  # fractional increase (0.1 means 10%); no maintainer policy is assumed.
  def compare(measurement, baselines, tolerance: nil)
    baseline = baselines[measurement.fetch("target")]
    measurement.fetch("fixtures").to_h do |id, metrics|
      previous = baseline && baseline[id]
      [id, previous ? compare_metrics(metrics, previous, tolerance) : { "status" => "missing_baseline" }]
    end
  end

  def compare_metrics(metrics, previous, tolerance)
    unless tolerance.is_a?(Numeric) && tolerance.finite? && tolerance >= 0
      raise ArgumentError, "Supply a finite, nonnegative tolerance for baseline comparisons"
    end

    regressions = METRICS.select { |key| metrics.fetch(key) > previous.fetch(key) * (1 + tolerance) }
    { "status" => regressions.empty? ? "pass" : "regression", "metrics" => regressions }
  end

  def median(values)
    sorted = values.sort
    (sorted[(sorted.length - 1) / 2] + sorted[sorted.length / 2]) / 2.0
  end

  def p95(values)
    values.sort.fetch((values.length * 0.95).ceil - 1)
  end

  # getrusage contains two timevals followed by ru_maxrss and thirteen longs.
  # Darwin reports bytes; Linux reports KiB. Windows reports peak working set.
  def rss_bytes # rubocop:disable Metrics/AbcSize -- Normalize the OS peak RSS units at the collection boundary.
    require "fiddle"
    return windows_rss_bytes if RUBY_PLATFORM.match?(/mingw|mswin/)

    raise "Unsupported benchmark RSS platform: #{RUBY_PLATFORM}" unless RUBY_PLATFORM.match?(/darwin|linux/)

    buffer = Fiddle::Pointer.malloc(18 * Fiddle::SIZEOF_LONG, Fiddle::RUBY_FREE)
    function = Fiddle::Function.new(Fiddle::Handle::DEFAULT["getrusage"],
                                    [Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
    raise "getrusage failed" unless function.call(0, buffer).zero?

    peak = buffer[4 * Fiddle::SIZEOF_LONG, Fiddle::SIZEOF_LONG].unpack1("l!")
    RUBY_PLATFORM.include?("darwin") ? peak : peak * 1024
  end

  def windows_rss_bytes
    library = Fiddle.dlopen("psapi.dll")
    function = Fiddle::Function.new(library["GetProcessMemoryInfo"],
                                    [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG], Fiddle::TYPE_INT)
    size = 8 + (8 * Fiddle::SIZEOF_SIZE_T)
    buffer = Fiddle::Pointer.malloc(size, Fiddle::RUBY_FREE)
    buffer[0, size] = "\0" * size
    buffer[0, 4] = [size].pack("L")
    raise "GetProcessMemoryInfo failed" if function.call(-1, buffer, size).zero?

    buffer[8, Fiddle::SIZEOF_SIZE_T].unpack1("J")
  end

  def subprocess(entry, iterations, library)
    environment = { "SVGPNG_TEST_NATIVE_LIBRARY" => library, "LANG" => "C", "LC_ALL" => "C", "TZ" => "UTC" }
    command = [RbConfig.ruby, "-I#{File.join(GoldenCorpus::REPOSITORY, "lib")}", __FILE__]
    output, errors, status = Open3.capture3(environment, *command,
                                            stdin_data: JSON.generate("entry" => entry, "iterations" => iterations),
                                            chdir: Dir.tmpdir)
    raise "Benchmark subprocess failed: #{errors}" unless status.success?

    JSON.parse(output)
  end

  def run(iterations:, library:) # rubocop:disable Metrics/MethodLength -- Validate and describe one corpus run.
    unless iterations.is_a?(Integer) && iterations.positive?
      raise ArgumentError,
            "iterations must be a positive integer"
    end

    library = File.realpath(library)
    manifest = GoldenCorpus.manifest
    GoldenCorpus.verify_inputs!(manifest)
    fixtures = manifest.fetch("fixtures").each_with_index.to_h do |entry, index|
      # The index distinguishes identical SVGs with different profiles or fonts.
      ["#{index}:#{entry.fetch("svg")}", subprocess(entry, iterations, library)]
    end
    summary(library, iterations, fixtures)
  end

  def summary(library, iterations, fixtures)
    { "target" => Gem::Platform.local.to_s, "ruby" => RUBY_DESCRIPTION, "iterations" => iterations,
      "library_sha256" => Digest::SHA256.file(library).hexdigest, "fixtures" => fixtures }
  end

  def inputs(entry)
    face = lambda do |file|
      Svgpng::FontFace.new(bytes: File.binread(File.join(GoldenCorpus::FONT_ROOT, file)), source_id: file)
    end
    { profile: entry.fetch("profile").transform_keys(&:to_sym),
      fonts: entry.fetch("fonts", {}).transform_values { |files| files.map(&face) },
      fallback_fonts: entry.fetch("fallback_fonts", []).map(&face) }
  end

  def render(source, options, expected_error)
    Svgpng.render(source, **options)
    raise "Expected #{expected_error}, but rendering succeeded" if expected_error
  rescue Svgpng::Error => e
    raise unless e.class.name == expected_error # rubocop:disable Style/ClassEqualityComparison -- Manifest stores a class name.
  end

  def measure(entry, iterations) # rubocop:disable Metrics/MethodLength, Metrics/AbcSize -- Keep instrumentation outside the render interval.
    source = entry.fetch("source") { File.binread(File.join(GoldenCorpus::ROOT, entry.fetch("svg"))) }
    options = inputs(entry)
    render(source, options, entry["error"]) if entry["warmup"]
    times = []
    allocations = []
    iterations.times do
      count = GC.stat(:total_allocated_objects)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      render(source, options, entry["error"])
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      allocated = GC.stat(:total_allocated_objects) - count
      times << elapsed
      allocations << allocated
    end
    { "median_wall_seconds" => median(times), "p95_wall_seconds" => p95(times),
      "median_ruby_allocations" => median(allocations) }
  end

  def worker
    require "svgpng"
    require "svgpng/native"
    library = File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"))
    Svgpng::Native.define_singleton_method(:packaged_library_path) { library }
    request = JSON.parse($stdin.read)
    measurement = measure(request.fetch("entry"), request.fetch("iterations"))
    puts JSON.generate(measurement.merge("max_rss_bytes" => rss_bytes))
  end
end

SvgpngBench.worker if $PROGRAM_NAME == __FILE__
