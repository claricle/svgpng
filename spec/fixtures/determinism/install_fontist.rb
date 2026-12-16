# frozen_string_literal: true

require "bundler/inline"
require "json"

# Bundler handles the shared lutaml-lml-lsp executable in lutaml and
# lutaml-model. Keep this optional install separate from the project bundle.
version = JSON.parse(File.binread(File.join(__dir__, "fontist.json"))).fetch("version")
gemfile(true) do
  source "https://rubygems.org"
  gem "fontist", version, require: false
end
