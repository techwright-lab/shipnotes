# frozen_string_literal: true

module Shipnotes
  module Differs
    # Reads the MCP `tools/list` shape: {"tools": [{name, inputSchema, outputSchema, ...}]}
    # or a bare list of tools.
    module McpTools
      DOCUMENTATION = %w[title description annotations].freeze

      module_function

      def call(base, head, _options = {})
        base_tools = index(JSON.parse(base))
        head_tools = index(JSON.parse(head))
        findings = []
        (base_tools.keys - head_tools.keys).each { |name| findings << finding(name, true, "tool removed") }
        (head_tools.keys - base_tools.keys).each { |name| findings << finding(name, false, "tool added") }
        (base_tools.keys & head_tools.keys).each { |name| findings.concat(tool_findings(name, base_tools[name], head_tools[name])) }
        findings.sort_by { |item| [ item.breaking ? 0 : 1, item.subject, item.message ] }
      end

      def index(catalog)
        tools = catalog.is_a?(Hash) ? catalog.fetch("tools", []) : catalog
        raise Error, "an MCP tool catalog must be a list of tools or {\"tools\": [...]}" unless tools.is_a?(Array)

        tools.to_h { |tool| [ tool.fetch("name"), tool ] }
      end

      def tool_findings(name, old, new)
        findings = JsonSchema.call(name, old["inputSchema"], new["inputSchema"], input: true, path: "input") +
                   JsonSchema.call(name, old["outputSchema"], new["outputSchema"], input: false, path: "output")
        changed = DOCUMENTATION.select { |key| old[key] != new[key] }
        findings << finding(name, false, "#{changed.join(', ')} changed") if changed.any?
        findings
      end

      def finding(name, breaking, message) = Finding.new(subject: name, breaking: breaking, internal: false, message: message)
    end
  end
end
