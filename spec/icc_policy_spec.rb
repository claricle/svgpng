# frozen_string_literal: true

require "spec_helper"
require "svgpng/native"
require "zlib"
require_relative "support/native_rendering_helpers"

RSpec.describe "ICC policy in the native renderer" do
  include NativeRenderingHelpers

  before do
    skip "set SVGPNG_TEST_NATIVE_LIBRARY for ICC policy verification" unless ENV["SVGPNG_TEST_NATIVE_LIBRARY"]

    allow(Svgpng::Native).to receive(:packaged_library_path)
      .and_return(File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY")))
  end

  # Generated linear RGB profile: D65, sRGB primaries, gamma 1.0 (not sRGB's
  # transfer curve). See docs/decisions/icc.md for provenance and regeneration.
  # Colour-managed [64, 128, 192] becomes approximately [137, 188, 225] in sRGB.
  let(:linear_rgb_profile) do
    <<~BASE64.delete("\n").unpack1("m0")
      AAACOGxjbXMEQAAAbW50clJHQiBYWVogB+oAAQABAAAAAAAAYWNzcEFQUEwAAAAAAAAAAAAAAAAA
      AAAAAAAAAAAAAAAAAPbWAAEAAAAA0y1sY21zAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
      AAAAAAAAAAAAAAAAAAAAAAALZGVzYwAAAQgAAAA0Y3BydAAAATwAAABMd3RwdAAAAYgAAAAUY2hh
      ZAAAAZwAAAAsclhZWgAAAcgAAAAUYlhZWgAAAdwAAAAUZ1hZWgAAAfAAAAAUclRSQwAAAgQAAAAQ
      Z1RSQwAAAgQAAAAQYlRSQwAAAgQAAAAQY2hybQAAAhQAAAAkbWx1YwAAAAAAAAABAAAADGVuVVMA
      AAAYAAAAHABSAEcAQgAgAGIAdQBpAGwAdAAtAGkAbm1sdWMAAAAAAAAAAQAAAAxlblVTAAAAMAAA
      ABwATgBvACAAYwBvAHAAeQByAGkAZwBoAHQALAAgAHUAcwBlACAAZgByAGUAZQBsAHlYWVogAAAA
      AAAA9tYAAQAAAADTLXNmMzIAAAAAAAEMQgAABd7///MlAAAHkwAA/ZD///uh///9ogAAA9wAAMBu
      WFlaIAAAAAAAAG+gAAA49QAAA5BYWVogAAAAAAAAJJ8AAA+EAAC2w1hZWiAAAAAAAABilwAAt4cA
      ABjZcGFyYQAAAAAAAAAAAAEAAGNocm0AAAAAAAMAAAAAo9cAAFR7AABMzQAAmZoAACZmAAAPXA==
    BASE64
  end

  def png_chunk(type, data)
    [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
  end

  def embedded_png(profile: nil)
    header = png_chunk("IHDR", [1, 1, 8, 2, 0, 0, 0].pack("NNC5"))
    iccp = profile ? png_chunk("iCCP", "linear RGB\0\0".b + Zlib::Deflate.deflate(profile)) : ""
    samples = png_chunk("IDAT", Zlib::Deflate.deflate([0, 64, 128, 192].pack("C*")))
    "\x89PNG\r\n\x1a\n".b + header + iccp + samples + png_chunk("IEND", "")
  end

  def render_embedded_png(bytes)
    body = %(<image width="1" height="1" href="data:image/png;base64,#{[bytes].pack("m0")}"/>)
    render_svg(body, width: 1, height: 1)
  end

  it "ignores an embedded PNG's ICC profile and emits no colour chunks" do
    tagged = embedded_png(profile: linear_rgb_profile)
    chunks = png_chunks(tagged)
    expect(chunks.map(&:first)).to eq(%w[IHDR iCCP IDAT IEND])
    expect(chunks[1].last).to start_with("linear RGB\0\0".b)
    expect(Zlib::Inflate.inflate(chunks[1].last.byteslice(12..))).to eq(linear_rgb_profile)

    result = render_embedded_png(tagged)
    untagged = render_embedded_png(embedded_png)

    expect(pixels(result)).to eq([[[64, 128, 192, 255]]])
    expect(result.png_bytes).to eq(untagged.png_bytes)
    expect(result.warnings).to eq([])
    # An allowlist rejects all colour/ancillary chunks, including future ones.
    expect(png_chunks(result.png_bytes).map(&:first)).to eq(%w[IHDR IDAT IEND])
  end
end
