# frozen_string_literal: true

module Shipnotes
  # A differ compares two versions of a contract file. It responds to
  # `call(base_text, head_text, options)` and returns Shipnotes::Finding values;
  # it raises Differs::Skipped when it cannot run here.
  module Differs
    Skipped = Class.new(Shipnotes::Error)
    BUILT_IN = { "openapi" => Openapi, "mcp_tools" => McpTools }.freeze

    module_function

    def resolve(name, config)
      return BUILT_IN.fetch(name) if BUILT_IN.key?(name)

      config.requires.each do |path|
        require File.expand_path(path, config.root)
      rescue ScriptError, StandardError => error
        raise Error, "could not load #{path} from `require`: #{error.class}: #{error.message}"
      end
      differ = lookup(name)
      raise Error, "differ #{name} must respond to call(base, head, options)" unless differ.respond_to?(:call)

      differ
    end

    def lookup(name)
      Object.const_get(name)
    rescue NameError
      raise Error, "unknown differ #{name}; use #{BUILT_IN.keys.join(' or ')}, or a class loaded through `require`"
    end
  end
end
