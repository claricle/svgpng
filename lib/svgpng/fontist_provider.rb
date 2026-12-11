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
      File.binread(font_path(font, filename))
    rescue Fontist::Errors::GeneralError, SystemCallError => e
      raise FontError, "Fontist could not resolve #{font.inspect} / #{filename.inspect}: #{e.message}"
    end

    def font_path(font, filename)
      paths = @paths[font] ||= Fontist::Font.install(font, confirmation: @confirmation, no_progress: true)
      matches = Array(paths).uniq.select { |path| File.basename(path) == filename }
      unless matches.size == 1
        raise FontError, "Fontist expected one file #{filename.inspect} for #{font.inspect}, found #{matches.size}"
      end

      matches.first
    end
  end
end
