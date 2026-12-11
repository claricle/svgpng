# frozen_string_literal: true

RSpec.describe Svgpng::FontManifest do
  let(:bytes) { { "primary" => "primary bytes", "secondary" => "fallback bytes" } }
  let(:manifest) do
    {
      fonts: bytes.map do |id, data|
        { id: id, name: "#{id} face", sha256: Digest::SHA256.hexdigest(data) }
      end,
      families: { "Primary" => ["primary"] },
      fallback: ["secondary"]
    }
  end

  it "resolves JSON into render keywords with a caller-supplied in-memory provider" do
    inputs = described_class.new(JSON.generate(manifest)).resolve(bytes.method(:fetch))
    primary = inputs.fetch(:fonts).fetch("Primary").first
    fallback = inputs.fetch(:fallback_fonts).first

    expect([primary.bytes, primary.source_id]).to eq(["primary bytes", "primary face"])
    expect([fallback.bytes, fallback.source_id, fallback.family]).to eq(["fallback bytes", "secondary face", nil])
  end

  it "preserves reference order and loads and hashes each pin once even when shared" do
    manifest[:families]["Primary"] = %w[primary secondary]
    manifest[:fallback] = %w[secondary primary]
    parsed = described_class.new(manifest)
    provider = double("byte provider")
    bytes.each do |id, data|
      expect(provider).to receive(:call).with(id).once.and_return(data)
      expect(Digest::SHA256).to receive(:hexdigest).with(data).once.and_call_original
    end

    inputs = parsed.resolve(provider)
    primary, secondary = inputs.fetch(:fonts).fetch("Primary")
    expect([primary.source_id, secondary.source_id]).to eq(["primary face", "secondary face"])
    expect(inputs.fetch(:fallback_fonts)).to eq([secondary, primary])
    expect(inputs.fetch(:fallback_fonts).first).to equal(secondary)
  end

  it "rejects bytes that do not match a pin" do
    parsed = described_class.new(manifest)
    expect { parsed.resolve(->(_id) { "different bytes" }) }
      .to raise_error(Svgpng::FontError, /SHA-256 mismatch.*primary/)
  end

  it "rejects unknown and duplicate fallback ids" do
    expect { described_class.new(manifest.merge(fallback: ["missing"])) }
      .to raise_error(Svgpng::FontError, /Unknown font face id.*missing/)
    expect { described_class.new(manifest.merge(fallback: %w[secondary secondary])) }
      .to raise_error(Svgpng::FontError, /Duplicate face id in fallback/)
  end

  it "rejects unknown keys in the manifest and its pins" do
    expect { described_class.new(manifest.merge(unexpected: true)) }
      .to raise_error(Svgpng::FontError, /Unknown font manifest key.*unexpected/)

    manifest[:fonts].first[:path] = "primary.ttf"
    expect { described_class.new(manifest) }
      .to raise_error(Svgpng::FontError, /Unknown font manifest key.*path/)
  end
end
