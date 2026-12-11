# frozen_string_literal: true

require "svgpng"

RSpec.configure { |config| config.filter_run_excluding :fontist unless ENV["SVGPNG_FONTIST"] }
