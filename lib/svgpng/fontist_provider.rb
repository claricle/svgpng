# frozen_string_literal: true

require "svgpng"
require "digest"

module Svgpng
  # Resolves manifest face ids before rendering. Fontist locates or installs
  # the named font through its formulas; an exact filename selects one face.
  class FontistProvider
    def initialize(fonts, confirmation: "no", platform_detector: nil)
      @fonts = fonts
      @confirmation = confirmation
      @platform = (platform_detector || method(:detect_platform)).call.to_s
      @paths = {}
    end

    def call(id)
      entry = @fonts.fetch(id) { raise FontError, "No Fontist mapping for font face #{id.inspect} on #{@platform}" }
      entry = platform_mapping(entry, id)

      read_font(mapping_value(entry, :font, id), mapping_value(entry, :filename, id))
    end

    private

    def detect_platform
      case RUBY_PLATFORM
      when /darwin/ then "macos"
      when /linux/ then "linux"
      when /mingw|mswin|cygwin/ then "windows"
      else RUBY_PLATFORM
      end
    end

    def platform_mapping(entry, id)
      validate_mapping(entry, id)
      platforms = entry.fetch(:platforms) { entry.fetch("platforms", {}) }
      validate_mapping(platforms, id)
      selected = platforms.fetch(@platform.to_sym) { platforms.fetch(@platform, entry) }
      validate_mapping(selected, id)
      selected
    end

    def validate_mapping(entry, id)
      return if entry.is_a?(Hash)

      raise FontError, "Expected a Fontist mapping for font face #{id.inspect} on #{@platform}"
    end

    def mapping_value(entry, key, id)
      value = entry.fetch(key) { entry[key.to_s] }
      return value if value.is_a?(String) && !value.strip.empty?

      raise FontError, "Fontist mapping for font face #{id.inspect} on #{@platform} requires a nonempty #{key}"
    end

    def read_font(font, filename)
      contents = begin
        require "fontist"
        font_paths(font, filename).map { |path| File.binread(path) }
      rescue LoadError => e
        raise FontError, "#{resolution_error(font, filename, e)}; add gem 'fontist' to your Gemfile"
      rescue StandardError => e
        raise resolution_error(font, filename, e)
      end

      unique_contents(contents, font, filename)
    end

    def unique_contents(contents, font, filename)
      return contents.first if contents.uniq { |bytes| Digest::SHA256.digest(bytes) }.size == 1

      raise FontError,
            "Fontist expected one unique file #{filename.inspect} for #{font.inspect}, found #{contents.size}"
    end

    def font_paths(font, filename)
      paths = @paths[font] ||= install_font(font)
      Array(paths).compact.uniq.select { |path| File.basename(path) == filename }
    end

    def install_font(font)
      # A system font can share the family name without matching the formula bytes.
      Fontist::Font.install(font, confirmation: @confirmation, no_progress: true, force: true)
    end

    def resolution_error(font, filename, error)
      FontError.new("Fontist could not resolve #{font.inspect} / #{filename.inspect}: #{error.class}: #{error.message}")
    end
  end
end
