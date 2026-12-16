# frozen_string_literal: true

require "spec_helper"
require_relative "../../scripts/native/receipt"

RSpec.describe NativeReceipt do
  let(:manifest) { GoldenCorpus.manifest }
  let(:target) { "arm64-darwin" }
  let(:library) { File.join(@directory, "renderer.dylib") }
  let(:manifest_path) { File.join(@directory, "manifest.json") }
  let(:receipt_path) { File.join(@directory, "receipt-#{target}.json") }

  around do |example|
    Dir.mktmpdir("receipt") do |directory|
      @directory = directory
      example.run
    end
  end

  before do
    File.binwrite(library, "renderer artifact")
    File.write(manifest_path, JSON.generate(manifest))
    allow(GoldenCorpus).to receive(:run) do |entry, _environment|
      result = entry.fetch("expected").dup
      result["png"] = [File.binread(File.join(GoldenCorpus::ROOT, entry.fetch("png")))].pack("m0") if entry["png"]
      result
    end
  end

  def write_receipt
    described_class.write(manifest_path: manifest_path, target: target, library: library, directory: @directory)
  end

  def expect_sorted_keys(value)
    case value
    when Hash
      expect(value.keys).to eq(value.keys.sort)
      value.each_value { |item| expect_sorted_keys(item) }
    when Array
      value.each { |item| expect_sorted_keys(item) }
    end
  end

  it "records artifact and input digests, observed PNGs, diagnostics and error classes" do
    expect(write_receipt).to eq(receipt_path)
    receipt = JSON.parse(File.read(receipt_path))
    expect(receipt.keys).to eq(%w[fixtures renderer schema_version target version])
    expect(receipt).to include("schema_version" => 1, "version" => Svgpng::VERSION, "target" => target)
    expect(receipt.fetch("renderer")).to eq("bytes" => 17,
                                            "sha256" => Digest::SHA256.hexdigest("renderer artifact"))
    expect(receipt.fetch("fixtures").size).to eq(manifest.fetch("fixtures").size)
    manifest.fetch("fixtures").each do |entry|
      actual = receipt.fetch("fixtures").find do |item|
        item["svg"] == entry["svg"] && item["png"] == entry["png"] && item["profile"] == entry["profile"]
      end
      expect(actual).to include(entry.slice("svg", "svg_sha256", "png", "profile"))
      expected = entry.fetch("expected").slice("width", "height", "warnings", "error")
      expect(actual).to include(expected)
      expect(actual["png_sha256"]).to eq(entry["png_sha256"])
      expect(GoldenCorpus).to have_received(:run).with(entry,
                                                       "SVGPNG_TEST_NATIVE_LIBRARY" => File.realpath(library)).twice
    end
    fallback = receipt.fetch("fixtures").find { |entry| entry["svg"] == "fallback.svg" }
    names = %w[NotoSans-Regular.ttf NotoSansDevanagari-Regular.ttf]
    expected_fonts = manifest.fetch("fonts").select { |font| names.include?(font["file"]) }
    expect(fallback.fetch("font_sha256s")).to eq(expected_fonts.to_h { |font| [font["file"], font["sha256"]] })
  end

  it "sorts keys recursively and fixtures deterministically without host metadata" do
    write_receipt
    original = File.read(receipt_path)
    receipt = JSON.parse(original)
    expect_sorted_keys(receipt)
    expect(receipt.fetch("fixtures").map { |entry| entry["svg"] }).to eq(manifest["fixtures"].map { |e| e["svg"] }.sort)
    expect(original).not_to include(@directory, GoldenCorpus::REPOSITORY, "timestamp", "source_id", "build")
    manifest["fixtures"].reverse!
    manifest["fonts"].reverse!
    File.write(manifest_path, JSON.generate(manifest))
    write_receipt
    expect(File.read(receipt_path)).to eq(original)
  end

  it "fails without writing a receipt when renders differ" do
    allow(GoldenCorpus).to receive(:run).and_return({ "png" => "first" }, { "png" => "second" })
    expect { write_receipt }.to raise_error(/Render mismatch/)
    expect(File).not_to exist(receipt_path)
  end

  it "fails when repeatable PNG bytes differ from the committed digest" do
    allow(GoldenCorpus).to receive(:run).and_return("png" => ["different PNG"].pack("m0"))
    expect { write_receipt }.to raise_error(/PNG SHA-256 mismatch/)
    expect(File).not_to exist(receipt_path)
  end

  it "fails when a successful fixture unexpectedly returns an error" do
    allow(GoldenCorpus).to receive(:run).and_return("error" => "Svgpng::InputError")
    expect { write_receipt }.to raise_error(/Unexpected error/)
    expect(File).not_to exist(receipt_path)
  end

  it "fails when an error fixture returns a different error class" do
    entry = manifest.fetch("fixtures").find { |item| item["error"] }
    allow(GoldenCorpus).to receive(:run).with(entry, anything).and_return("error" => "Svgpng::OtherError")
    expect { write_receipt }.to raise_error(/Error class mismatch/)
    expect(File).not_to exist(receipt_path)
  end
end
