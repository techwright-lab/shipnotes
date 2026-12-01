# frozen_string_literal: true

module Shipnotes
  module Differs
    # Compares two JSON Schemas from a caller's side. An input schema breaks
    # when a call that was valid becomes invalid; an output schema breaks when
    # a field a caller reads disappears or changes type.
    module JsonSchema
      module_function

      def call(subject, old, new, input:, path:, internal: false)
        old ||= {}
        new ||= {}
        findings = []
        add = ->(breaking, message) { findings << Finding.new(subject: subject, breaking: breaking, internal: internal, message: message) }
        # An output with no declared type promised nothing, so declaring one breaks no caller.
        if old["type"] != new["type"] && (input || old.key?("type"))
          add.call(true, "#{path} type changed from #{old['type'].inspect} to #{new['type'].inspect}")
        end
        if input
          (Array(new["required"]) - Array(old["required"])).each { |name| add.call(true, "#{path}.#{name} is now required") }
          (Array(old["enum"]) - Array(new["enum"])).each { |value| add.call(true, "#{path} no longer accepts #{value.inspect}") } if old["enum"]
          add.call(true, "#{path} now restricts values to an enum") if new["enum"] && !old["enum"]
        else
          (Array(old["required"]) - Array(new["required"])).each { |name| add.call(true, "#{path}.#{name} is no longer always present") }
          (Array(new["enum"]) - Array(old["enum"])).each { |value| add.call(true, "#{path} may return #{value.inspect}") } if old["enum"]
        end
        old_properties = old["properties"] || {}
        new_properties = new["properties"] || {}
        (old_properties.keys - new_properties.keys).each { |name| add.call(true, "#{path}.#{name} removed") }
        (new_properties.keys - old_properties.keys).each do |name|
          add.call(false, "#{path}.#{name} added") unless input && Array(new["required"]).include?(name)
        end
        (old_properties.keys & new_properties.keys).each do |name|
          findings.concat(call(subject, old_properties[name], new_properties[name], input: input, path: "#{path}.#{name}", internal: internal))
        end
        if old["items"].is_a?(Hash) || new["items"].is_a?(Hash)
          findings.concat(call(subject, old["items"], new["items"], input: input, path: "#{path}[]", internal: internal))
        end
        add.call(false, "#{path} documentation changed") if findings.empty? && old != new
        findings
      end
    end
  end
end
