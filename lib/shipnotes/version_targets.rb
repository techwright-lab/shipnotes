# frozen_string_literal: true

module Shipnotes
  class VersionTargets
    Error = Class.new(Shipnotes::Error)

    def initialize(config)
      @files = config.versioning.files
    end

    def paths = @files.map(&:path)
    def any? = @files.any?

    # Yields each relative path for its text, so the same code reads the
    # working tree or a git revision. Missing files are left out.
    def read
      @files.each_with_object({}) do |file, versions|
        text = yield(file.path)
        next unless text

        versions[file.label] = extract(file, text)
      end
    end

    # Every file is rewritten in memory first, so one bad file leaves all of them untouched.
    def write(root, version)
      contents = @files.map do |file|
        path = File.join(root, file.path)
        raise Error, "#{file.path} does not exist" unless File.file?(path)

        [ path, replace(file, File.read(path), version) ]
      end
      contents.each { |path, text| File.write(path, text) }
    end

    private

      def extract(file, text)
        if file.json
          JSON.parse(text).dig(*file.json)&.to_s
        else
          match = text.match(file.pattern)
          match && (match.names.include?("version") ? match[:version] : match[1])
        end
      rescue JSON::ParserError => error
        raise Error, "#{file.path} is not valid JSON: #{error.message}"
      end

      def replace(file, text, version)
        return replace_json(file, text, version) if file.json

        matches = text.to_enum(:scan, file.pattern).map { Regexp.last_match }
        raise Error, "#{file.path} must match its pattern exactly once (found #{matches.size})" unless matches.size == 1

        match = matches.first
        group = match.names.include?("version") ? "version" : 1
        text[0...match.begin(group)] + version + text[match.end(group)..]
      end

      def replace_json(file, text, version)
        document = JSON.parse(text)
        *parents, key = file.json
        target = parents.empty? ? document : document.dig(*parents)
        raise Error, "#{file.path} has no #{file.json.join('.')}" unless target.is_a?(Hash) && target.key?(key)

        target[key] = version
        "#{JSON.pretty_generate(document)}\n"
      end
  end
end
