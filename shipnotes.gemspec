# frozen_string_literal: true

require_relative "lib/shipnotes/version"

Gem::Specification.new do |spec|
  spec.name = "shipnotes"
  spec.version = Shipnotes::VERSION
  spec.authors = [ "TechWright Labs" ]
  spec.email = [ "engineering@techwright.io" ]

  spec.summary = "Changelog entries as files, checked in CI, released with a computed version"
  spec.description = "One YAML file per change, a pull request check that knows which entries a diff needs, " \
                     "semantic version bumps computed from the entries, breaking-change detection for OpenAPI " \
                     "and MCP contracts, a rendered CHANGELOG.md, and an optional Rails engine that publishes " \
                     "the changelog as HTML, JSON and Atom."
  spec.homepage = "https://github.com/techwright-lab/shipnotes"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata["rubygems_mfa_required"] = "true"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["documentation_uri"] = "https://techwright-lab.github.io/shipnotes/"
  spec.metadata["changelog_uri"] = "https://techwright-lab.github.io/shipnotes/changelog/"
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*", "app/**/*", "config/**/*", "exe/*", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  end
  spec.bindir = "exe"
  spec.executables = [ "shipnotes" ]
  spec.require_paths = [ "lib" ]
end
