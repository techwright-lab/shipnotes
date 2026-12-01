# frozen_string_literal: true

module Shipnotes
  class Repository
    Problem = Data.define(:path, :message) do
      def to_s = "#{path}: #{message}"
    end

    attr_reader :config, :source

    def initialize(config, source: Source::Filesystem.new(config.root))
      @config = config
      @source = source
      @schema = Schema.new(config)
    end

    def entries
      @entries ||= files(config.unreleased_dir).filter_map do |path|
        data = parse(path)
        next unless data.is_a?(Hash)

        Entry.new(id: File.basename(path, ".yml"), data: data)
      end
    end

    def releases
      @releases ||= files(config.releases_dir).filter_map do |path|
        data = parse(path)
        next unless data.is_a?(Hash) && @schema.release_errors(data, File.basename(path)).empty?

        Release.from_h(data)
      end.sort_by { |release| Release.sort_key(release) }
    end

    def released_entries
      releases.flat_map(&:entries).to_h { |entry| [ entry.id, entry ] }
    end

    def last_version = releases.reverse_each.find(&:version)&.version

    def problems
      problems = source.list(config.directory).filter_map do |path|
        name = File.basename(path)
        next if name.start_with?(".")

        file_problems(path).map { |message| Problem.new(path, message) }
      end.flatten
      problems + duplicate_problems
    end

    private

      def files(directory)
        source.list(directory).select { |path| File.dirname(path) == directory && path.end_with?(".yml") }
      end

      def parse(path)
        YamlFile.parse(source.read(path))
      rescue Psych::Exception
        nil
      end

      def file_problems(path)
        return [ "only .yml files belong in #{config.directory}/" ] unless path.end_with?(".yml")

        data = YamlFile.parse(source.read(path))
        case File.dirname(path)
        when config.unreleased_dir
          slug = File.basename(path, ".yml")
          (slug.match?(Entry::SLUG) ? [] : [ "file name must be a lowercase slug (a-z, 0-9, -)" ]) + @schema.entry_errors(data)
        when config.releases_dir
          @schema.release_errors(data, File.basename(path))
        else
          [ "belongs in #{config.unreleased_dir}/ or #{config.releases_dir}/" ]
        end
      rescue Psych::Exception => error
        [ "is not valid YAML: #{error.message}" ]
      end

      def duplicate_problems
        seen = {}
        problems = []
        releases.each do |release|
          release.entries.each do |entry|
            if seen[entry.id]
              problems << Problem.new("#{config.releases_dir}/#{release.id}.yml", "entry #{entry.id} is already in release #{seen[entry.id]}")
            end
            seen[entry.id] ||= release.id
          end
        end
        entries.each do |entry|
          next unless seen[entry.id]

          problems << Problem.new("#{config.unreleased_dir}/#{entry.id}.yml",
                                  "id #{entry.id} is already in release #{seen[entry.id]}; pick a new file name")
        end
        problems
      end
  end
end
