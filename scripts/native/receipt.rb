# frozen_string_literal: true

require_relative "../../spec/support/golden_corpus"
require_relative "../../lib/svgpng/version"

# Usage: ruby scripts/native/receipt.rb MANIFEST TARGET NATIVE_LIBRARY [OUTPUT_DIRECTORY]
module NativeReceipt
  module_function

  def write(manifest_path:, target:, library:, directory: ".")
    raise ArgumentError, "Invalid target" unless /\A[a-zA-Z0-9][a-zA-Z0-9_.-]*\z/.match?(target)

    manifest = JSON.parse(File.read(manifest_path))
    GoldenCorpus.verify_inputs!(manifest)
    data = build(manifest, target, File.realpath(library))
    path = File.join(directory, "receipt-#{target}.json")
    File.write(path, "#{JSON.pretty_generate(sorted(data))}\n")
    path
  end

  def build(manifest, target, library)
    fonts = manifest.fetch("fonts").to_h { |font| [font.fetch("file"), font.fetch("sha256")] }
    fixtures = manifest.fetch("fixtures").map { |entry| fixture(entry, fonts, library) }
    { "schema_version" => 1, "version" => Svgpng::VERSION, "target" => target,
      "renderer" => { "sha256" => Digest::SHA256.file(library).hexdigest, "bytes" => File.size(library) },
      "fixtures" => fixtures.sort_by { |entry| [entry.fetch("svg"), JSON.generate(sorted(entry))] } }
  end

  def fixture(entry, fonts, library)
    first = GoldenCorpus.run(entry, "SVGPNG_TEST_NATIVE_LIBRARY" => library)
    second = GoldenCorpus.run(entry, "SVGPNG_TEST_NATIVE_LIBRARY" => library)
    raise "Render mismatch: #{entry.fetch("svg")}" unless first == second

    inputs = entry.slice("svg", "svg_sha256", "png", "profile")
    inputs["font_sha256s"] = font_digests(entry, fonts)
    inputs.merge(observation(entry, first))
  end

  def font_digests(entry, fonts)
    names = entry.fetch("fonts", {}).values.flatten + entry.fetch("fallback_fonts", [])
    names.uniq.to_h { |name| [name, fonts.fetch(name)] }
  end

  def observation(entry, result)
    return error_observation(entry, result) if entry["error"]

    raise "Unexpected error: #{entry.fetch("svg")}" if result["error"]

    digest = Digest::SHA256.hexdigest(result.fetch("png").unpack1("m0"))
    raise "PNG SHA-256 mismatch: #{entry.fetch("svg")}" unless digest == entry.fetch("png_sha256")

    result.slice("width", "height", "warnings").merge("png_sha256" => digest)
  end

  def error_observation(entry, result)
    raise "Error class mismatch: #{entry.fetch("svg")}" unless result["error"] == entry.fetch("error")

    { "error" => result.fetch("error") }
  end

  def sorted(value)
    case value
    when Hash then value.keys.sort.to_h { |key| [key, sorted(value.fetch(key))] }
    when Array then value.map { |item| sorted(item) }
    else value
    end
  end
end

if $PROGRAM_NAME == __FILE__
  NativeReceipt.write(manifest_path: ARGV.fetch(0), target: ARGV.fetch(1),
                      library: ARGV.fetch(2), directory: ARGV.fetch(3, "."))
end
