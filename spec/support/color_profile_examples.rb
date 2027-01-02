# frozen_string_literal: true

require "svgpng/native"
require_relative "golden_corpus"

RSpec.shared_examples "deterministic PNG color declarations" do
  # Original ICC v2 matrix display profile with linear curves and D50-adapted RGB primaries.
  let(:icc_path) { File.join(__dir__, "../fixtures/linear-rgb.icc") }
  let(:header) { ["IHDR", [1, 1, 8, 6, 0, 0, 0].pack("NNC5")] }
  let(:image) { ["IDAT", ["08d763103209fb0f000294019c"].pack("H*")] }

  before do
    allow(Svgpng::Native).to receive(:packaged_library_path)
      .and_return(File.realpath(ENV.fetch("SVGPNG_TEST_NATIVE_LIBRARY")))
  end

  it "encodes only the perceptual sRGB declaration between IHDR and IDAT" do
    png = encode_pixel(:srgb)
    expect(encode_pixel(:srgb)).to eq(png)
    expect(GoldenCorpus.chunks(png)).to eq([header, ["sRGB", "\0"], image, ["IEND", ""]])
    expect(Digest::SHA256.hexdigest(png)).to eq("a5f33f473c44de432d1fcb90c42fec5acaeb6bd2beaf3c18bc15e6fbfe429a5f")
  end

  it "pins the complete iCCP stream and embeds the original RGB profile regardless of its filename" do
    png = encode_pixel(icc_path)
    expect(encode_pixel(icc_path)).to eq(png)
    expect(Digest::SHA256.hexdigest(png)).to eq("3c2131415ac172441981e005149b77f017a2678dbb122d74b49f7ba7938d4d1f")
    chunks = GoldenCorpus.chunks(png)
    expect(chunks).to match([header, ["iCCP", a_kind_of(String)], image, ["IEND", ""]])
    data = chunks.fetch(1).last
    expect(data.byteslice(0, 5)).to eq("ICC\0\0")
    expect(Zlib::Inflate.inflate(data.byteslice(5..))).to eq(File.binread(icc_path))
    Dir.mktmpdir do |dir|
      copy = File.join(dir, "renamed.icc")
      File.binwrite(copy, File.binread(icc_path))
      expect(encode_pixel(copy)).to eq(png)
    end
  end
end
