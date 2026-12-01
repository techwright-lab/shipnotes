# frozen_string_literal: true

module Shipnotes
  module YamlFile
    module_function

    def parse(text)
      normalize(YAML.safe_load(text.to_s, permitted_classes: [ Date ], aliases: false))
    end

    def dump(value) = YAML.dump(value)

    def normalize(value)
      case value
      when Hash then value.to_h { |key, nested| [ key.to_s, normalize(nested) ] }
      when Array then value.map { |item| normalize(item) }
      when Date then value.iso8601
      else value
      end
    end
  end
end
