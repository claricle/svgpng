# frozen_string_literal: true

require "json"

module Svgpng
  # Pins faces once in fonts: [{id:, sha256:}]. The families map and fallback
  # array refer to those ids. The caller supplies bytes by id. An optional
  # name on a pin supplies its diagnostic source_id, which defaults to the id.
  class FontManifest
    def initialize(manifest)
      manifest = JSON.parse(manifest) if manifest.is_a?(String)
      fields = fields_for(manifest, %w[fonts families fallback])
      @pins = parse_pins(fields["fonts"])
      @families = parse_families(fields["families"])
      @fallback = references(fields["fallback"])
      raise FontError, "Duplicate face id in fallback" unless @fallback.uniq == @fallback

      freeze
    rescue JSON::ParserError => e
      raise FontError, "Invalid font manifest JSON: #{e.message}"
    end

    # Returns keyword arguments for Svgpng.render. The provider must respond to
    # call(id) with the raw font bytes.
    def resolve(provider)
      faces = @pins.to_h { |id, pin| [id, resolve_face(provider, id, pin)] }
      fonts = @families.transform_values { |ids| faces.values_at(*ids) }
      { fonts: fonts, fallback_fonts: faces.values_at(*@fallback) }
    end

    private

    def fields_for(object, keys)
      raise FontError, "Expected a font manifest object" unless object.is_a?(Hash)

      object.each_with_object({}) do |(key, value), fields|
        key = key.to_s if key.is_a?(Symbol)
        raise FontError, "Unknown font manifest key #{key.inspect}" unless keys.include?(key)
        raise FontError, "Duplicate font manifest key #{key.inspect}" if fields.key?(key)

        fields[key] = value
      end
    end

    def parse_pins(entries)
      raise FontError, "fonts must be an array" unless entries.is_a?(Array)

      entries.each_with_object({}) do |entry, pins|
        fields = fields_for(entry, %w[id name sha256])
        id = label(fields["id"], "Face id")
        raise FontError, "Duplicate face id #{id.inspect}" if pins.key?(id)

        pins[id] = parse_pin(fields, id)
      end.freeze
    end

    def parse_pin(fields, id)
      digest = fields["sha256"]
      unless digest.is_a?(String) && /\A[0-9a-f]{64}\z/i.match?(digest)
        raise FontError, "Invalid SHA-256 for face #{id.inspect}"
      end

      [label(fields.fetch("name", id), "Face name"), digest.downcase.freeze].freeze
    end

    def parse_families(families)
      raise FontError, "families must be an object" unless families.is_a?(Hash)

      families.to_h do |family, ids|
        refs = references(ids)
        raise FontError, "Font family must reference at least one face" if refs.empty?

        [label(family, "Font family"), refs]
      end.freeze
    end

    def references(ids)
      raise FontError, "Expected an array of font face ids" unless ids.is_a?(Array)

      ids.map do |id|
        raise FontError, "Unknown font face id #{id.inspect}" unless @pins.key?(id)

        id.dup.freeze
      end.freeze
    end

    def label(value, field)
      return value.dup.freeze if value.is_a?(String) && !value.strip.empty?

      raise FontError, "#{field} must be a nonempty string"
    end

    def resolve_face(provider, id, pin)
      name, digest = pin
      face = FontFace.new(bytes: provider.call(id), source_id: name)
      raise FontError, "SHA-256 mismatch for font face #{id.inspect}" unless face.sha256 == digest

      face
    end
  end
end
