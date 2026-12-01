# frozen_string_literal: true

module Shipnotes
  # Creates one unreleased entry. On a terminal it asks for each field the
  # flags left out; elsewhere it fails with the flags it still needs.
  class EntryWriter
    Error = Class.new(Shipnotes::Error)
    MAX_SLUG = 60

    def initialize(config, input: $stdin, output: $stdout, interactive: input.respond_to?(:tty?) && input.tty?)
      @config = config
      @input = input
      @output = output
      @interactive = interactive
    end

    def call(values: {}, slug: nil)
      data = collect(values.transform_keys(&:to_s))
      errors = Schema.new(@config).entry_errors(data)
      raise Error, "the entry is not valid:\n#{errors.map { |error| "  #{error}" }.join("\n")}" if errors.any?

      slug = slug ? check_slug(slug) : unique_slug(slugify(data["title"].to_s))
      relative = File.join(@config.unreleased_dir, "#{slug}.yml")
      path = File.join(@config.root, relative)
      raise Error, "#{relative} already exists" if File.exist?(path)

      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, YamlFile.dump(data))
      relative
    end

    def slugify(text)
      slug = text.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")[0, MAX_SLUG].to_s.sub(/-+\z/, "")
      slug.empty? ? "change" : slug
    end

    private

      def collect(values)
        unknown = values.keys - @config.fields.keys
        raise Error, "unknown fields: #{unknown.join(', ')}" if unknown.any?

        data = {}
        missing = []
        @config.fields.each_value do |field|
          raw = values[field.name]
          value = if raw.is_a?(String)
            field.coerce(raw)
          elsif !raw.nil?
            raw
          elsif @interactive && field.name != "bump"
            ask(field)
          else
            field.default
          end
          if Field.blank?(value)
            missing << field if field.required
          else
            data[field.name] = value
          end
        end
        return data if missing.empty?

        flags = missing.map { |field| "--#{field.name.tr('_', '-')} #{placeholder(field)}" }
        raise Error, "missing required fields: #{missing.map(&:name).join(', ')}\n  pass #{flags.join(' ')}"
      end

      def ask(field)
        label = field.description ? "#{field.name} (#{field.description})" : field.name
        label += " [#{field.values.join(', ')}]" if field.values.any?
        label += " (comma separated)" if field.type == "list"
        label += " (optional)" unless field.required
        label += " [#{field.default}]" if field.default
        loop do
          @output.print("#{label}: ")
          line = @input.gets
          return field.default if line.nil?

          text = line.strip
          return field.default if text.empty? && !field.required
          next @output.puts("  #{field.name} is required") if text.empty?

          text = field.values[text.to_i - 1] if field.type == "enum" && text.match?(/\A\d+\z/) && text.to_i.between?(1, field.values.size)
          value = field.coerce(text)
          errors = field.errors(value)
          return value if errors.empty?

          @output.puts("  #{errors.join('; ')}")
        end
      end

      def placeholder(field)
        case field.type
        when "enum" then field.values.join("|")
        when "list" then field.values.any? ? field.values.join(",") : "a,b"
        when "date" then "YYYY-MM-DD"
        when "boolean" then "true|false"
        else "TEXT"
        end
      end

      def check_slug(slug)
        raise Error, "slug #{slug.inspect} must be lowercase letters, digits and -" unless slug.match?(Entry::SLUG)

        slug
      end

      def unique_slug(base)
        taken = Repository.new(@config).then { |repository| repository.entries.map(&:id) + repository.released_entries.keys }
        taken += Dir.glob(File.join(@config.root, @config.unreleased_dir, "*.yml")).map { |path| File.basename(path, ".yml") }
        return base unless taken.include?(base)

        (2..).lazy.map { |number| "#{base}-#{number}" }.find { |candidate| !taken.include?(candidate) }
      end
  end
end
