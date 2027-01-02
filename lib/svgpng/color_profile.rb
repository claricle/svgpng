# frozen_string_literal: true

require "digest"

module Svgpng
  # Snapshot the caller's declaration once so encoding and diagnostics agree.
  class ColorProfile
    attr_reader :icc_bytes, :sha256

    def initialize(value)
      @icc_bytes = read_icc(value).freeze unless value == :srgb
      @sha256 = Digest::SHA256.hexdigest(@icc_bytes || "sRGB\0").freeze
      freeze
    end

    private

    def read_icc(value)
      path = File.path(value)
      raise ProfileError, "Expected a regular ICC file" unless File.file?(path)

      bytes = File.open(path, "rb") { |file| read_bytes(file) }
      raise ProfileError, "Expected an RGB ICC profile" unless rgb_profile?(bytes)

      bytes
    rescue SystemCallError, IOError, ArgumentError, TypeError
      raise ProfileError, "color_profile must be nil, :srgb or a readable ICC file path", cause: nil
    end

    def read_bytes(file)
      size = file.size
      raise LimitError, "ICC profile exceeds buffer limit" if size > RenderProfile::MAX_BUFFER_BYTES

      file.read(size)
    end

    def rgb_profile?(bytes)
      bytes && valid_size?(bytes) &&
        bytes.byteslice(36, 4) == "acsp" && bytes.byteslice(16, 4) == "RGB " &&
        bytes.unpack1("@128N") <= (bytes.bytesize - 132) / 12
    end

    def valid_size?(bytes)
      return false unless bytes.bytesize >= 132 && bytes.unpack1("N") == bytes.bytesize

      # libpng requires four-byte alignment starting with ICC major version 4.
      bytes.getbyte(8) < 4 || (bytes.bytesize % 4).zero?
    end
  end
end
