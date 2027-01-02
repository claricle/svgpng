# frozen_string_literal: true

require "open3"
require "tmpdir"

RSpec.describe "Native RGBA conversion core" do
  it "converts channels and rows with checked bounds and separate buffer ownership" do
    # This developer test builds only the dependency-free pixel core. Installation
    # and rendering never invoke a compiler.
    Dir.mktmpdir("svgpng-rgba") do |directory|
      root = File.expand_path("../native/svgpng_shim", __dir__)
      executable = File.join(directory, "test_rgba")
      output, status = Open3.capture2e(
        "cc", "-std=c99", "-Wall", "-Wextra", "-Werror", "-pedantic",
        File.join(root, "rgba.c"), File.join(root, "test_rgba.c"), "-o", executable
      )
      expect(status.success?).to be(true), output

      output, status = Open3.capture2e(executable)
      expect(status.success?).to be(true), output
      expect(output).to include("RGBA conversion assertions passed")
    end
  end
end

if ENV["SVGPNG_TEST_NATIVE_LIBRARY"]
  require_relative "support/color_profile_examples"

  RSpec.describe "Rendered PNG color declarations", :color_profile do
    def encode_pixel(value)
      svg = '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">' \
            '<rect width="1" height="1" fill="#123456"/></svg>'
      result = Svgpng.render(svg, profile: { color_profile: value }, fonts: {}, fallback_fonts: [])
      identity = value == :srgb ? "sRGB\0" : File.binread(value)
      expect(result.color_profile_sha256).to eq(Digest::SHA256.hexdigest(identity))
      expect(result.color_profile_sha256).to be_frozen
      result.png_bytes
    end

    include_examples "deterministic PNG color declarations"
  end
end
