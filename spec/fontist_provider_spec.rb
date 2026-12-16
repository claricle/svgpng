# frozen_string_literal: true

require "svgpng/fontist_provider"
require "tmpdir"
require "open3"

RSpec.describe Svgpng::FontistProvider do
  let(:mapping) do
    { "regular" => { font: "Example Sans", filename: "ExampleSans-Regular.ttf" },
      "bold" => { font: "Example Sans", filename: "ExampleSans-Bold.ttf" } }
  end
  let(:provider) { described_class.new(mapping) }
  let(:fontist_font) { Class.new }
  let(:fontist_error) { Class.new(StandardError) }
  let(:bytes) { "\x00\x01\x00\x00\xfffont bytes".b }
  let(:manifest) do
    Svgpng::FontManifest.new(
      fonts: [{ id: "regular", name: "pinned face", sha256: Digest::SHA256.hexdigest(bytes) }],
      families: { "Example Sans" => ["regular"] }, fallback: ["regular"]
    )
  end

  around do |example|
    Dir.mktmpdir("svgpng-fontist") do |directory|
      @regular_path = File.join(directory, "ExampleSans-Regular.ttf")
      @bold_path = File.join(directory, "ExampleSans-Bold.ttf")
      File.binwrite(@regular_path, bytes)
      File.binwrite(@bold_path, "bold bytes")
      example.run
    end
  end

  before do
    stub_const("Fontist::Font", fontist_font)
    stub_const("Fontist::Errors::GeneralError", fontist_error)
    allow(provider).to receive(:require).with("fontist").and_return(true)
  end

  it "selects the exact file and leaves digest checking and source ids to the manifest" do
    expect(fontist_font).to receive(:install).with("Example Sans", confirmation: "no", no_progress: true, force: true)
                                             .once.and_return([@bold_path, @regular_path])
    expect(File).to receive(:binread).with(@regular_path).once.and_call_original
    expect(File).to receive(:binread).with(@bold_path).once.and_call_original

    inputs = manifest.resolve(provider)
    face = inputs.fetch(:fonts).fetch("Example Sans").first
    expect(face.bytes).to eq(bytes)
    expect(face.bytes.encoding).to eq(Encoding::BINARY)
    expect(face.source_id).to eq("pinned face")
    expect(inputs.fetch(:fallback_fonts).first).to equal(face)
    expect(provider.call("bold")).to eq("bold bytes")
  end

  it "rejects changed font bytes through the manifest digest check" do
    allow(fontist_font).to receive(:install).and_return([@regular_path])
    File.binwrite(@regular_path, "changed bytes")

    expect { manifest.resolve(provider) }.to raise_error(Svgpng::FontError, /SHA-256 mismatch.*regular/)
  end

  ["Example Sans.ttf", "ExampleSans-Regular.ttf"].each do |system_filename|
    it "resolves the pinned formula font when the system has #{system_filename}" do
      directory = File.join(File.dirname(@regular_path), "system")
      Dir.mkdir(directory)
      system_path = File.join(directory, system_filename)
      File.binwrite(system_path, "system font bytes")
      allow(fontist_font).to receive(:install) do |_font, **options|
        options[:force] ? [@regular_path] : [system_path]
      end

      face = manifest.resolve(provider).fetch(:fonts).fetch("Example Sans").first
      expect(face.bytes).to eq(bytes)
    end
  end

  it "resolves byte-identical copies from multiple installation locations" do
    copies = Array.new(4) do |index|
      directory = File.join(File.dirname(@regular_path), "installation-#{index}")
      Dir.mkdir(directory)
      path = File.join(directory, File.basename(@regular_path))
      File.binwrite(path, bytes)
      path
    end
    allow(fontist_font).to receive(:install).and_return([@bold_path, *copies, @regular_path])

    face = manifest.resolve(provider).fetch(:fonts).fetch("Example Sans").first
    expect(face.bytes).to eq(bytes)
    expect(face.bytes.encoding).to eq(Encoding::BINARY)

    [*copies, @regular_path].each { |path| File.binwrite(path, "changed bytes") }
    expect { manifest.resolve(provider) }.to raise_error(Svgpng::FontError, /SHA-256 mismatch.*regular/)
  end

  it "loads Fontist only when the provider is called" do
    script = <<~RUBY
      require "svgpng/fontist_provider"
      Svgpng::FontistProvider.new({})
      abort "Fontist was loaded" if defined?(Fontist)
    RUBY
    output, status = Open3.capture2e(RbConfig.ruby, "-Ilib", "-e", script)
    expect(status.success?).to be(true), output
  end

  it "explains how to install the optional gem when it cannot be loaded" do
    allow(provider).to receive(:require).with("fontist").and_raise(LoadError, "cannot load such file -- fontist")
    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /add gem 'fontist' to your Gemfile/)
  end

  it "rejects an unmapped face before loading Fontist" do
    expect(provider).not_to receive(:require)
    expect { provider.call("unknown") }.to raise_error(Svgpng::FontError, /No Fontist mapping.*unknown/)
  end

  it "accepts string keys in a face mapping" do
    mapping["regular"] = { "font" => "Example Sans", "filename" => "ExampleSans-Regular.ttf" }
    allow(fontist_font).to receive(:install).with("Example Sans", anything).and_return([@regular_path])

    expect(provider.call("regular")).to eq(bytes)
  end

  context "with platform mappings" do
    let(:platform) { :macos }
    let(:provider) { described_class.new(mapping, platform_detector: -> { platform }) }

    before do
      mapping["regular"][:platforms] = {
        macos: { font: "Example Mac", filename: "Mac-Regular.ttf" },
        linux: { font: "Example Linux", filename: "Linux-Regular.ttf" },
        windows: { font: "Example Windows", filename: "Windows-Regular.ttf" }
      }
    end

    %i[macos linux windows].each do |target|
      context "on #{target}" do
        let(:platform) { target }

        before do
          entry = mapping["regular"][:platforms].fetch(target)
          @platform_path = File.join(File.dirname(@regular_path), entry.fetch(:filename))
          File.binwrite(@platform_path, bytes)
          expect(fontist_font).to receive(:install)
            .with(entry.fetch(:font), confirmation: "no", no_progress: true, force: true)
            .and_return([@regular_path, @platform_path])
        end

        it "resolves the override filename against the same manifest pin" do
          face = manifest.resolve(provider).fetch(:fonts).fetch("Example Sans").first

          expect(face.bytes).to eq(bytes)
          expect(face.sha256).to eq(Digest::SHA256.hexdigest(bytes))
          expect(face.source_id).to eq("pinned face")
        end

        it "rejects different bytes even when the platform mapping supplies its own digest" do
          File.binwrite(@platform_path, "different platform bytes")
          mapping["regular"][:platforms][target][:sha256] = Digest::SHA256.hexdigest("different platform bytes")

          expect { manifest.resolve(provider) }.to raise_error(Svgpng::FontError, /SHA-256 mismatch.*regular/)
        end
      end
    end

    it "uses the default mapping when the platform has no override" do
      mapping["regular"][:platforms].delete(:macos)
      expect(fontist_font).to receive(:install).with("Example Sans", anything).and_return([@regular_path])

      expect(provider.call("regular")).to eq(bytes)
    end

    it "allows platform-only mappings and string keys from JSON" do
      mapping["regular"] = { "platforms" => { "macos" => {
        "font" => "Example Sans", "filename" => "ExampleSans-Regular.ttf"
      } } }
      expect(fontist_font).to receive(:install).with("Example Sans", anything).and_return([@regular_path])

      expect(provider.call("regular")).to eq(bytes)
    end

    it "names the face and platform when neither an override nor a default applies" do
      mapping["regular"] = { platforms: { linux: { font: "Example Linux", filename: "Linux-Regular.ttf" } } }
      expect(provider).not_to receive(:require)

      expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*macos/)
    end

    [nil, [], "macos"].each do |invalid|
      it "rejects a malformed platforms object #{invalid.inspect}" do
        mapping["regular"][:platforms] = invalid
        expect(provider).not_to receive(:require)

        expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*macos/)
      end

      it "rejects a malformed selected mapping #{invalid.inspect} instead of using the default" do
        mapping["regular"][:platforms][:macos] = invalid
        expect(provider).not_to receive(:require)

        expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*macos/)
      end
    end

    it "requires a complete override instead of mixing sources with the default" do
      mapping["regular"][:platforms][:macos].delete(:filename)
      expect(provider).not_to receive(:require)

      expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*macos.*filename/)
    end
  end

  {
    "arm64-darwin" => "macos", "x86_64-linux-musl" => "linux", "x64-mingw-ucrt" => "windows",
    "x64-mswin64" => "windows", "x86_64-cygwin" => "windows", "x86_64-freebsd" => "x86_64-freebsd"
  }.each do |host, target|
    it "detects #{host} as #{target} by default" do
      stub_const("RUBY_PLATFORM", host)
      mapping["regular"] = { platforms: { target => {
        font: "Example Sans", filename: "ExampleSans-Regular.ttf"
      } } }
      provider = described_class.new(mapping)
      allow(provider).to receive(:require).with("fontist").and_return(true)
      expect(fontist_font).to receive(:install).with("Example Sans", anything).and_return([@regular_path])

      expect(provider.call("regular")).to eq(bytes)
    end
  end

  [{ font: "Example Sans" }, { font: "Example Sans", filename: "" }].each do |entry|
    it "rejects a missing or empty filename in #{entry.inspect}" do
      mapping["regular"] = entry
      expect(fontist_font).not_to receive(:install)

      expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*filename/)
    end
  end

  it "rejects an empty font name" do
    mapping["regular"][:font] = ""
    expect(fontist_font).not_to receive(:install)

    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /regular.*font/)
  end

  it "ignores nil entries returned alongside installed font paths" do
    allow(fontist_font).to receive(:install).and_return([nil, @regular_path])

    expect(provider.call("regular")).to eq(bytes)
  end

  it "excludes the network smoke spec unless explicitly enabled" do
    output, status = Open3.capture2e(
      { "SVGPNG_FONTIST" => nil }, RbConfig.ruby, "-S", "rspec", __FILE__, "--dry-run", "--format", "documentation"
    )

    expect(status.success?).to be(true), output
    expect(output).to include("accepts string keys in a face mapping")
    expect(output).not_to include("resolves a real formula font into bytes")
  end

  it "rejects missing files instead of choosing another style" do
    allow(fontist_font).to receive(:install).and_return([@bold_path])
    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /ExampleSans-Regular.ttf.*found 0/)
  end

  it "rejects ambiguous files instead of depending on filesystem order" do
    directory = File.join(File.dirname(@regular_path), "other")
    Dir.mkdir(directory)
    other_path = File.join(directory, File.basename(@regular_path))
    File.binwrite(other_path, bytes.reverse)
    allow(fontist_font).to receive(:install).and_return([@regular_path, other_path])
    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /ExampleSans-Regular.ttf.*found 2/)
  end

  it "reports Fontist installation failures as font errors" do
    allow(fontist_font).to receive(:install).and_raise(fontist_error, "download failed")
    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /Example Sans.*download failed/)
  end

  it "reports unreadable font files as font errors" do
    allow(fontist_font).to receive(:install).and_return([@regular_path])
    File.unlink(@regular_path)
    expect { provider.call("regular") }.to raise_error(Svgpng::FontError, /Fontist could not resolve.*Regular.ttf/)
  end

  it "wraps Faraday connection failures during font downloads" do
    stub_const("Faraday::ConnectionFailed", Class.new(StandardError))
    failure = Faraday::ConnectionFailed.new("connection refused")
    allow(fontist_font).to receive(:install).and_raise(failure)

    expect { provider.call("regular") }
      .to raise_error(Svgpng::FontError, /Example Sans.*ExampleSans-Regular.ttf.*Faraday::ConnectionFailed/) do |error|
        expect(error.message).to include("connection refused")
        expect(error.cause).to equal(failure)
      end
  end

  it "wraps Git failures during formula repository fetches" do
    stub_const("Git::FailedError", Class.new(StandardError))
    failure = Git::FailedError.new("formula clone failed")
    allow(fontist_font).to receive(:install).and_raise(failure)

    expect { provider.call("regular") }
      .to raise_error(Svgpng::FontError, /Example Sans.*ExampleSans-Regular.ttf.*Git::FailedError/) do |error|
        expect(error.message).to include("formula clone failed")
        expect(error.cause).to equal(failure)
      end
  end

  it "passes explicit license confirmation through to Fontist" do
    provider = described_class.new(mapping, confirmation: "yes")
    allow(provider).to receive(:require).with("fontist").and_return(true)
    expect(fontist_font).to receive(:install).with("Example Sans", confirmation: "yes", no_progress: true, force: true)
                                             .and_return([@regular_path])
    expect(provider.call("regular")).to eq(bytes)
  end
end

RSpec.describe "Fontist download", :fontist do
  before do
    Gem::Specification.find_by_name("fontist")
  rescue Gem::MissingSpecError
    skip "The optional fontist gem is unavailable in this bundle"
  end

  it "resolves a real formula font into bytes" do
    require "fontist"
    Fontist::Formula.update_formulas_repo
    provider = Svgpng::FontistProvider.new(
      { "dejavu-regular" => { font: "DejaVu Sans", filename: "DejaVuSans.ttf" } }
    )

    expect(provider.call("dejavu-regular").byteslice(0, 4)).to eq("\x00\x01\x00\x00".b)
  end
end
