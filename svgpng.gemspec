# frozen_string_literal: true

require_relative "lib/svgpng/version"

# rubocop:disable Metrics/BlockLength
Gem::Specification.new do |spec|
  spec.name = "svgpng"
  spec.version = Svgpng::VERSION
  spec.authors = ["Ribose Inc."]
  spec.email = ["open.source@ribose.com"]

  spec.summary = "Explicit-input SVG to PNG rendering boundary"
  spec.description = <<~HEREDOC
    Svgpng renders SVG bytes to PNG bytes behind an explicit-input Ruby
    boundary: the caller supplies the document and every font face, and the
    API accepts no filesystem, network, base-directory, resource-map or
    loader input. Rendering runs in a packaged native renderer with fixed,
    pre-allocation limits; without a matching package for the host platform
    it raises Svgpng::UnsupportedPlatformError. Requiring the gem does not
    load native code or probe system libraries. The vendored dependency
    licences and the renderer's provenance manifest ship with the gem.
  HEREDOC
  spec.homepage = "https://github.com/claricle/svgpng"
  spec.license = "BSD-3-Clause"
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["lib/**/*.rb", "docs/**/*", "README.adoc", "vendor/manifest.yml",
                   "vendor/rust-dependencies.json", "vendor/licenses/**/*"].select { |path| File.file?(path) }
  spec.add_dependency "fiddle"
  spec.require_paths = ["lib"]
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"
  spec.metadata["rubygems_mfa_required"] = "true"
end
# rubocop:enable Metrics/BlockLength
