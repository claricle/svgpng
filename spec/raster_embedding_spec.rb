# frozen_string_literal: true

require "spec_helper"
require "svgpng/native"
require "zlib"
require_relative "support/native_rendering_helpers"

RSpec.describe "embedded raster images" do
  include NativeRenderingHelpers

  before do
    skip "set SVGPNG_TEST_NATIVE_LIBRARY for real-artifact raster verification" unless ENV["SVGPNG_TEST_NATIVE_LIBRARY"]
    allow(Svgpng::Native).to receive(:packaged_library_path)
      .and_return(File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY")))
  end

  # Synthetic 1x1 red images; see fixtures/raster/README.md for generation.
  let(:raster_data) do
    {
      "jpeg" => "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ" \
                "EBAQEBAQEBAQEBAQEBAQEBAQEBAQH/2wBDAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB" \
                "AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQH/wAARCAABAAEDAREAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EAB" \
                "QQAQAAAAAAAAAAAAAAAAAAAAD/xAAVAQEBAAAAAAAAAAAAAAAAAAAJCv/EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAM" \
                "AwEAAhEDEQA/ABfFOv4f/9k=",
      "gif" => "R0lGODdhAQABAIEAAP8AAAAAAAAAAAAAACwAAAAAAQABAAAIBAABBAQAOw==",
      "webp" => "UklGRhwAAABXRUJQVlA4TA8AAAAvAAAAAAcQ/Y/+ByKi/wEA"
    }
  end

  def embedded_image(mime, data)
    %(<image width="1" height="1" href="data:#{mime};base64,#{data}"/>)
  end

  def png_chunk(type, data)
    [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
  end

  def red_png(width: 1, height: 1)
    "\x89PNG\r\n\x1a\n".b +
      png_chunk("IHDR", [width, height, 8, 6, 0, 0, 0].pack("NNC5")) +
      png_chunk("IDAT", Zlib::Deflate.deflate("\0\xff\0\0\xff".b)) + png_chunk("IEND", "")
  end

  { "jpeg" => [254, 0, 0, 255], "gif" => [255, 0, 0, 255], "webp" => [255, 0, 0, 255] }.each do |format, pixel|
    it "renders a data: #{format} image" do
      result = render_svg(embedded_image("image/#{format}", raster_data.fetch(format)))
      expect(pixels(result)).to eq([[pixel, [0, 0, 0, 0]]])
      expect(result.warnings).to eq([])
    end
  end

  it "renders a nested data: SVG image" do
    source = '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">' \
             '<rect width="1" height="1" fill="red"/></svg>'
    result = render_svg(embedded_image("image/svg+xml", [source].pack("m0")))
    expect(pixels(result)).to eq([[[255, 0, 0, 255], [0, 0, 0, 0]]])
    expect(result.warnings).to eq([])
  end

  it "raises InputError for malformed base64 and can render afterwards" do
    expect { render_svg(embedded_image("image/png", "!")) }.to raise_error(Svgpng::InputError)
    result = render_svg(embedded_image("image/png", [red_png].pack("m0")))
    expect(pixels(result)).to eq([[[255, 0, 0, 255], [0, 0, 0, 0]]])
  end

  it "ignores a tiny PNG claiming huge dimensions without a public warning" do
    # Valid chunk CRCs, but only one pixel of IDAT: this is not a valid huge image.
    data = red_png(width: 0x7fff_ffff, height: 0x7fff_ffff)
    expect(data.bytesize).to be < 100
    result = render_svg(embedded_image("image/png", [data].pack("m0")))
    expect(pixels(result)).to eq([[[0, 0, 0, 0]] * 2])
    expect(result.warnings).to eq([])
  end
end
