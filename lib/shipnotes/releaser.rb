# frozen_string_literal: true

module Shipnotes
  # Moves every unreleased entry into one release file, bumps the version
  # files and re-renders the changelog.
  class Releaser
    Error = Class.new(Shipnotes::Error)
    Result = Data.define(:id, :date, :version, :previous_version, :level, :entries, :written, :deleted, :dry_run)

    # The one rule for which version a release may carry, shared with the PR
    # check so a release PR is held to what `release` would have written. The
    # first release has nothing to bump from, so it may keep the starting version.
    def self.version_errors(config:, current:, computed:, chosen:, first_release:)
      return chosen ? [ "this project does not version releases (versioning.scheme: none)" ] : [] unless config.versioning.semver?
      return [] unless chosen
      return [ "#{chosen.inspect} is not a MAJOR.MINOR.PATCH version" ] unless Semver.valid?(chosen)

      version = Semver.parse(chosen)
      base = Semver.parse(current)
      errors = []
      errors << "version #{chosen} must be greater than #{current}" if first_release ? version < base : version <= base
      if computed && !first_release && version.core < Semver.parse(computed).core
        errors << "version #{chosen} is below #{computed}, which the entries require"
      end
      errors
    end

    def self.current_version(config, repository, versions)
      repository.last_version || versions.values.compact.first || config.versioning.initial
    end

    def initialize(config, today: Date.today)
      @config = config
      @repository = Repository.new(config)
      @targets = VersionTargets.new(config)
      @today = today
    end

    def call(version: nil, date: nil, dry_run: false)
      problems = @repository.problems
      raise Error, "fix the changelog first:\n#{problems.join("\n")}" if problems.any?

      entries = @repository.entries
      return nil if entries.empty?

      date = parse_date(date)
      last = @repository.releases.last
      raise Error, "release date #{date.iso8601} is before the last release (#{last.id}, #{last.date})" if last && date.iso8601 < last.date
      current = self.class.current_version(@config, @repository, versions)
      check_targets(current)
      final = final_version(current, entries, version)
      id = release_id(date, final)
      path = File.join(@config.releases_dir, "#{id}.yml")
      raise Error, "#{path} already exists" if File.exist?(File.join(@config.root, path))

      release = Release.new(id: id, date: date.iso8601, version: @config.versioning.semver? ? (final || current) : nil, entries: entries)
      result = Result.new(id: id, date: date.iso8601, version: release.version, previous_version: (current if @config.versioning.semver?),
                          level: @config.versioning.semver? ? VersionBump.new(@config.versioning).level(entries) : nil,
                          entries: entries.map(&:id), written: [ path, *written_extras(final, current) ],
                          deleted: entries.map { |entry| entry_path(entry) }, dry_run: dry_run)
      write(release, path, final, current) unless dry_run
      result
    end

    private

      def versions = @targets.read { |path| read(path) }

      def read(path)
        full = File.join(@config.root, path)
        File.file?(full) ? File.read(full) : nil
      end

      def check_targets(current)
        return unless @config.versioning.semver?

        missing = @targets.paths.reject { |path| File.file?(File.join(@config.root, path)) }
        raise Error, "version files not found: #{missing.join(', ')}" if missing.any?

        wrong = versions.reject { |_label, value| value == current }
        return if wrong.empty?

        raise Error, wrong.map { |label, value| "#{label} is #{value.inspect}, but the release history is at #{current}" }.join("\n")
      end

      def final_version(current, entries, chosen)
        semver = @config.versioning.semver?
        computed = VersionBump.new(@config.versioning).next_version(current, entries) if semver
        errors = self.class.version_errors(config: @config, current: current, computed: computed, chosen: chosen,
                                           first_release: @repository.releases.empty?)
        raise Error, errors.join("\n") if errors.any?

        chosen || computed if semver
      end

      def release_id(date, version)
        return version if @config.versioning.version_ids?

        prefix = date.strftime("%Y.%m.%d")
        taken = @repository.releases.map(&:id).filter_map { |id| id.match(Release::DATE_ID) && id.start_with?("#{prefix}.") && id.split(".").last.to_i }
        "#{prefix}.#{taken.max.to_i + 1}"
      end

      def write(release, path, final, current)
        @targets.write(@config.root, final) if final && final != current
        full = File.join(@config.root, path)
        FileUtils.mkdir_p(File.dirname(full))
        File.write(full, YamlFile.dump(release.to_h))
        release.entries.each { |entry| File.delete(File.join(@config.root, entry_path(entry))) }
        Renderer.new(@config).write
      end

      def written_extras(final, current)
        extras = final && final != current ? @targets.paths : []
        extras + [ @config.render.output ].compact
      end

      def entry_path(entry) = File.join(@config.unreleased_dir, "#{entry.id}.yml")

      def parse_date(value)
        return @today if value.nil?
        return value if value.is_a?(Date)
        raise Error, "--date must be YYYY-MM-DD" unless Field.date?(value.to_s)

        Date.iso8601(value.to_s)
      end
  end
end
