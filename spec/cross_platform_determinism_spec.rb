# frozen_string_literal: true

require "spec_helper"
require "json"
require "digest"
require "open3"
require "tmpdir"

RSpec.describe "cross-platform text determinism" do
  root = File.expand_path("fixtures/determinism", __dir__)
  expected = JSON.parse(File.binread(File.join(root, "expected.json")))

  it "pins the complete SVG corpus, font manifest and Fontist mapping" do
    expect(Dir[File.join(root, "*.svg")].map { |path| File.basename(path) }.sort)
      .to eq(expected.fetch("fixtures").keys.sort)
    expect(Digest::SHA256.file(File.join(root, "fonts.json")).hexdigest).to eq(expected.fetch("manifest_sha256"))
    expect(Digest::SHA256.file(File.join(root, "fontist.json")).hexdigest).to eq(expected.fetch("fontist_sha256"))
    expected.fetch("fixtures").each do |name, entry|
      expect(Digest::SHA256.file(File.join(root, name)).hexdigest).to eq(entry.fetch("svg_sha256"))
    end
  end

  context "with real Fontist fonts and the native renderer", :fontist do
    before(:context) do
      # Fontist is optional and deliberately absent from the gem's bundle.
      # A clean child loads the installed version pinned by fontist.json.
      Dir.mktmpdir("svgpng-determinism") do |directory|
        output = File.join(directory, "actual.json")
        command = [RbConfig.ruby, "-I#{File.expand_path("../lib", __dir__)}",
                   File.join(root, "render.rb"), output]
        run = -> { Open3.capture3(*command) }
        stdout, stderr, status = defined?(Bundler) ? Bundler.with_unbundled_env(&run) : run.call
        raise "Determinism render failed:\n#{stdout}\n#{stderr}" unless status.success?

        @actual = JSON.parse(File.binread(output))
        File.binwrite(ENV.fetch("SVGPNG_DETERMINISM_REPORT"), File.binread(output)) if ENV["SVGPNG_DETERMINISM_REPORT"]
      end
    end

    expected.fetch("fixtures").each do |name, entry|
      it "matches the committed PNG SHA-256 and font selection for #{name}" do
        expect(@actual.except("fixtures")).to eq(expected.except("fixtures"))
        expect(@actual.fetch("fixtures").keys).to eq(expected.fetch("fixtures").keys)
        expect(@actual.fetch("fixtures").fetch(name)).to eq(entry)
      end
    end
  end
end
