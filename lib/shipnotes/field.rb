# frozen_string_literal: true

module Shipnotes
  Field = Data.define(:name, :type, :required, :values, :default, :description)

  class Field
    TYPES = %w[string text enum list date boolean].freeze
    DATE = /\A\d{4}-\d{2}-\d{2}\z/

    def self.blank?(value)
      value.nil? || (value.respond_to?(:empty?) && value.empty?) || (value.is_a?(String) && value.strip.empty?)
    end

    def self.date?(value)
      value.is_a?(String) && value.match?(DATE) && Date.iso8601(value) && true
    rescue Date::Error
      false
    end

    def errors(value)
      case type
      when "string", "text"
        value.is_a?(String) ? [] : [ "#{name} must be a string" ]
      when "enum"
        values.include?(value) ? [] : [ "#{name} must be one of #{values.join(', ')}" ]
      when "list" then list_errors(value)
      when "date"
        self.class.date?(value) ? [] : [ "#{name} must be a YYYY-MM-DD date" ]
      when "boolean"
        [ true, false ].include?(value) ? [] : [ "#{name} must be true or false" ]
      end
    end

    # Turns text typed at a prompt or passed as --field into the stored value.
    def coerce(text)
      case type
      when "list" then text.split(",").map(&:strip).reject(&:empty?)
      when "boolean" then %w[true yes y 1].include?(text.strip.downcase)
      else text.strip
      end
    end

    private

      def list_errors(value)
        unless value.is_a?(Array) && value.any? && value.all?(String)
          return [ "#{name} must be a non-empty list#{" of #{values.join(', ')}" if values.any?}" ]
        end
        return [ "#{name} lists a value twice" ] unless value.uniq.size == value.size

        unknown = values.any? ? value - values : []
        unknown.any? ? [ "#{name} has unknown values: #{unknown.join(', ')} (allowed: #{values.join(', ')})" ] : []
      end
  end
end
