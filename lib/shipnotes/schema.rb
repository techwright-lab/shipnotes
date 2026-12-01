# frozen_string_literal: true

module Shipnotes
  class Schema
    RELEASE_KEYS = %w[release date version entries].freeze

    def initialize(config)
      @config = config
    end

    def entry_errors(data)
      return [ "must be a mapping" ] unless data.is_a?(Hash)

      fields = @config.fields
      errors = []
      unknown = data.keys - fields.keys
      errors << "unknown fields: #{unknown.join(', ')}" if unknown.any?
      fields.each_value do |field|
        value = data[field.name]
        if Field.blank?(value)
          errors << "#{field.name} is required" if field.required
        else
          errors.concat(field.errors(value))
        end
      end
      errors.concat(rule_errors(data))
    end

    def release_errors(data, file_name)
      return [ "must be a mapping" ] unless data.is_a?(Hash)

      errors = []
      unknown = data.keys - RELEASE_KEYS
      errors << "unknown fields: #{unknown.join(', ')}" if unknown.any?
      id = data["release"].to_s
      errors << "release id is missing" if id.empty?
      errors << "release #{id} does not match its file name" unless file_name == "#{id}.yml"
      errors << "date must be a YYYY-MM-DD date" unless Field.date?(data["date"])
      errors.concat(release_id_errors(data, id))
      entries = data["entries"]
      return errors << "entries must be a non-empty list" unless entries.is_a?(Array) && entries.any?

      entries.each_with_index do |entry, index|
        unless entry.is_a?(Hash) && entry["id"].to_s.match?(Entry::SLUG)
          errors << "entries[#{index}] needs a slug id"
          next
        end
        entry_errors(entry.except("id")).each { |error| errors << "entries[#{index}] (#{entry['id']}): #{error}" }
      end
      errors
    end

    private

      def release_id_errors(data, id)
        errors = []
        version = data["version"]
        errors << "version must be a MAJOR.MINOR.PATCH version" if version && !Semver.valid?(version)
        if (match = id.match(Release::DATE_ID))
          errors << "date #{data['date']} does not match release #{id}" unless data["date"].to_s == match.captures.first(3).join("-")
        elsif Semver.valid?(id)
          errors << "version #{version.inspect} does not match release #{id}" unless version == id
        else
          errors << "release must be a version or a YYYY.MM.DD.N id"
        end
        errors
      end

      def rule_errors(data)
        @config.rules.flat_map do |rule|
          next [] unless rule.when.all? { |name, values| (Array(data[name]).map(&:to_s) & values).any? }

          condition = rule.when.map { |name, values| "#{name} #{values.join('/')}" }.join(", ")
          missing = rule.require.select { |name| Field.blank?(data[name]) }
          rejected = rule.reject.select { |name, values| values.include?(data[name].to_s.strip) }.keys
          problems = missing.map { |name| "#{name} is required when #{condition}" } +
                     rejected.map { |name| "#{name} cannot be #{data[name].to_s.strip.inspect} when #{condition}" }
          rule.message && problems.any? ? [ rule.message ] : problems
        end
      end
  end
end
