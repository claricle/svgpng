# frozen_string_literal: true

# Test-only entry point shared by acceptance and explicit digest generation.
require "json"
require "digest"
require "svgpng/fontist_provider"
require "svgpng/native"

root = __dir__
mapping = JSON.parse(File.binread(File.join(root, "fontist.json")))
gem "fontist", mapping.fetch("version")
provider = Svgpng::FontistProvider.new(mapping.fetch("fonts"))
manifest_bytes = File.binread(File.join(root, "fonts.json"))
inputs = Svgpng::FontManifest.new(manifest_bytes).resolve(provider)

# Match the existing golden runner: only this test process may select a build.
if ENV["SVGPNG_TEST_NATIVE_LIBRARY"]
  library = File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY"))
  Svgpng::Native.define_singleton_method(:packaged_library_path) { library }
end

fixtures = Dir[File.join(root, "*.svg")].to_h do |path|
  source = File.binread(path)
  result = Svgpng.render(source, profile: {}, **inputs)
  raise "Unexpected font substitution in #{path}" unless result.warnings.empty?

  [File.basename(path), { svg_sha256: Digest::SHA256.hexdigest(source),
                          png_sha256: Digest::SHA256.hexdigest(result.png_bytes),
                          width: result.width, height: result.height,
                          font_manifest: result.font_manifest }]
end
receipt = { manifest_sha256: Digest::SHA256.hexdigest(manifest_bytes),
            fontist_sha256: Digest::SHA256.file(File.join(root, "fontist.json")).hexdigest,
            profile: {}, fixtures: fixtures }
File.binwrite(ARGV.fetch(0), "#{JSON.pretty_generate(receipt)}\n")
