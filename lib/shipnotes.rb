# frozen_string_literal: true

require "date"
require "erb"
require "fileutils"
require "json"
require "open3"
require "yaml"

module Shipnotes
  Error = Class.new(StandardError)

  class << self
    def configuration
      @configuration ||= EngineConfiguration.new
    end

    def configure
      yield configuration
    end
  end
end

require_relative "shipnotes/version"
require_relative "shipnotes/semver"
require_relative "shipnotes/yaml_file"
require_relative "shipnotes/surface"
require_relative "shipnotes/field"
require_relative "shipnotes/config"
require_relative "shipnotes/entry"
require_relative "shipnotes/release"
require_relative "shipnotes/source"
require_relative "shipnotes/schema"
require_relative "shipnotes/repository"
require_relative "shipnotes/version_bump"
require_relative "shipnotes/version_targets"
require_relative "shipnotes/renderer"
require_relative "shipnotes/releaser"
require_relative "shipnotes/git_diff"
require_relative "shipnotes/finding"
require_relative "shipnotes/differs/json_schema"
require_relative "shipnotes/differs/mcp_tools"
require_relative "shipnotes/differs/openapi"
require_relative "shipnotes/differs"
require_relative "shipnotes/check"
require_relative "shipnotes/github_labels"
require_relative "shipnotes/publication"
require_relative "shipnotes/entry_writer"
require_relative "shipnotes/init"
require_relative "shipnotes/cli"
require_relative "shipnotes/engine_configuration"
require_relative "shipnotes/engine" if defined?(Rails::Engine)
