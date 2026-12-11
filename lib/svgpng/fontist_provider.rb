# frozen_string_literal: true

require "svgpng"

module Svgpng
  # Resolves manifest face ids before rendering. Fontist locates or installs
  # the named font through its formulas; an exact filename selects one face.
  class FontistProvider
    def initialize(fonts, confirmation: "no")
      @fonts = fonts
      @confirmation = confirmation
      @paths = {}
    end

    def call(id)
      entry = @fonts.fetch(id) { raise FontError, "No Fontist mapping for font face #{id.inspect}" }
      load_fontist
      read_font(entry.fetch(:font), entry.fetch(:filename))
    end

    private

    def load_fontist
      require "fontist"
    rescue LoadError => e
      raise FontError, "Fontist is unavailable; add gem 'fontist' to your Gemfile: #{e.message}"
    end

    def read_font(font, filename)
      matches = font_paths(font, filename)
      contents = matches.map { |path| File.binread(path) }.uniq
      unless contents.size == 1
        raise FontError,
              "Fontist expected one unique file #{filename.inspect} for #{font.inspect}, found #{matches.size}"
      end

      contents.first
    rescue SystemCallError => e
      raise resolution_error(font, filename, e)
    end

    def font_paths(font, filename)
      paths = @paths[font] ||= install_font(font, filename)
      Array(paths).uniq.select { |path| File.basename(path) == filename }
    end

    def install_font(font, filename)
      # A system font can share the family name without matching the formula bytes.
      Fontist::Font.install(font, confirmation: @confirmation, no_progress: true, force: true)
    rescue StandardError => e
      # Fontist can propagate failures from its download and Git dependencies.
      raise resolution_error(font, filename, e)
    end

    def resolution_error(font, filename, error)
      FontError.new("Fontist could not resolve #{font.inspect} / #{filename.inspect}: #{error.message}")
    end
  end
end
