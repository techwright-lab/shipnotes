# frozen_string_literal: true

module Shipnotes
  # The pull request gate: entries are valid, the diff carries the entries its
  # changes need, versions move only through a release, and a breaking
  # contract change is declared as one.
  class Check
    Result = Data.define(:errors, :notes) do
      def passed? = errors.empty?
    end

    def initialize(config, base:, entry_required: true, oasdiff: nil)
      @config = config
      @diff = GitDiff.new(config.root, base)
      @entry_required = entry_required
      @oasdiff = oasdiff
      @targets = VersionTargets.new(config)
      @errors = []
      @notes = []
    end

    def call
      check_schema
      check_uncommitted
      release = check_versions
      check_entry_required unless release
      check_breaking
      Result.new(errors: @errors, notes: @notes)
    end

    private

      def head = @head ||= Repository.new(@config, source: @diff.head_source)
      def base = @base ||= Repository.new(@config, source: @diff.base_source)

      def check_schema
        head.problems.each { |problem| @errors << "schema: #{problem}" }
      end

      def check_uncommitted
        @diff.uncommitted(@config.directory).each do |path|
          @notes << "#{path} is not committed, so this check does not see it"
        end
      end

      def entry_changes(*statuses)
        @diff.changes.filter_map do |change|
          next unless statuses.include?(change.status) && File.dirname(change.path) == @config.unreleased_dir
          next unless change.path.end_with?(".yml")

          change
        end
      end

      def added_entries
        @added_entries ||= begin
          ids = entry_changes("A").map { |change| File.basename(change.path, ".yml") }
          head.entries.select { |entry| ids.include?(entry.id) }
        end
      end

      def release_changes = @diff.changes.select { |change| File.dirname(change.path) == @config.releases_dir }

      def check_versions
        base_versions = @targets.read { |path| @diff.base_source.read(path) }
        head_versions = @targets.read { |path| @diff.head_source.read(path) }
        edited = head_versions.select { |label, value| base_versions.key?(label) && base_versions[label] != value }.keys
        return false if edited.empty? && release_changes.empty?

        if adopting?
          @notes << "adopting Shipnotes: the base has no Shipnotes files, so release files and versions are not checked against `shipnotes release`"
          return false
        end

        errors = verify_release(base_versions, head_versions)
        if errors.empty?
          @notes << "release PR verified"
          return true
        end

        @errors << "versions: #{(edited + release_changes.map(&:path)).uniq.join(', ')} changed, but this diff is not a valid " \
                   "release; versions and release files come only from `shipnotes release`"
        errors.each { |error| @errors << "versions: #{error}" }
        false
      end

      # The PR that adopts Shipnotes may backfill past releases; schema still validates them.
      def adopting? = @diff.base_source.read(Config::FILE).nil? && @diff.base_source.list(@config.directory).empty?

      def verify_release(base_versions, head_versions)
        changes = release_changes
        added = changes.select { |change| change.status == "A" }
        return [ "a release adds exactly one release file and changes no other" ] unless added.size == 1 && changes.size == 1
        return [ "a release PR adds no unreleased entries" ] if added_entries.any?

        path = added.first.path
        data = YamlFile.parse(@diff.head_source.read(path).to_s)
        return [ "#{path} is not a release file" ] unless data.is_a?(Hash) && data["entries"].is_a?(Array) && data["release"]

        release = Release.from_h(data)
        moved = entry_changes("D").filter_map do |change|
          entry = YamlFile.parse(@diff.base_source.read(change.path).to_s)
          Entry.new(id: File.basename(change.path, ".yml"), data: entry) if entry.is_a?(Hash)
        end
        errors = []
        errors << "the release entries must be exactly the unreleased files it deletes" unless sort(release.entries) == sort(moved)
        errors.concat(release_version_errors(release, moved, base_versions, head_versions))
        errors.concat(stray_file_errors(path, moved))
        errors
      rescue Psych::Exception, KeyError, NoMethodError => error
        [ "#{path} could not be read as a release: #{error.message}" ]
      end

      def release_version_errors(release, moved, base_versions, head_versions)
        return [] unless @config.versioning.semver?

        current = Releaser.current_version(@config, base, base_versions)
        computed = VersionBump.new(@config.versioning).next_version(current, moved)
        errors = []
        if release.version.nil?
          errors << "the release has no version"
        elsif !(computed.nil? && release.version == current)
          errors.concat(Releaser.version_errors(config: @config, current: current, computed: computed, chosen: release.version,
                                                first_release: base.releases.empty?))
        end
        errors << "release id must be #{release.version}" if @config.versioning.version_ids? && release.id != release.version
        head_versions.each do |label, value|
          errors << "#{label} is #{value}, expected #{release.version}" unless value == release.version
        end
        errors
      end

      def stray_file_errors(release_path, moved)
        allowed = [ release_path, @config.render.output, *@targets.paths ] +
                  moved.map { |entry| File.join(@config.unreleased_dir, "#{entry.id}.yml") }
        stray = @diff.changes.map(&:path) - allowed.compact
        stray.empty? ? [] : [ "a release PR changes only the release, its entries, version files and the changelog; also changed: #{stray.join(', ')}" ]
      end

      def sort(entries) = entries.map(&:to_h).sort_by { |entry| entry["id"].to_s }

      def check_entry_required
        required, any_entry = required_surfaces
        return if required.empty? && !any_entry

        needs = required.any? ? "surfaces: #{required.join(', ')}" : "any entry"
        unless @entry_required
          @notes << "entry rule skipped (this diff would need: #{needs})"
          return
        end

        if added_entries.empty?
          @errors << "entry: this diff needs a changelog entry (#{needs}); add one with `shipnotes new`"
          return
        end

        provided = added_entries.flat_map(&:surfaces).uniq
        (required - provided).each do |surface|
          @errors << "entry: this diff changes the #{surface} surface; add an entry whose surfaces include #{surface}"
        end
      end

      # Returns the surfaces the diff touches and whether it needs some entry
      # even when it touches none.
      def required_surfaces
        paths = @diff.changes.map(&:path).reject { |path| path.start_with?("#{@config.directory}/") }
        required = @config.surfaces.values.select { |surface| paths.any? { |path| surface.match?(path) } }.map(&:key)
        any_entry = @config.check.require_entry == "always" &&
                    paths.any? { |path| @config.check.ignore.none? { |pattern| Surface.glob_match?(pattern, path) } }
        triggered.each do |trigger|
          if trigger.surface
            required << trigger.surface
          else
            any_entry = true
          end
          @notes << "trigger: #{trigger.name}"
        end
        [ required.uniq, any_entry ]
      end

      def triggered
        @config.triggers.select do |trigger|
          @diff.changed_lines.any? do |path, lines|
            trigger.path_match?(path) && lines.any? { |line| line[1..].match?(trigger.pattern) }
          end
        end
      end

      def check_breaking
        @config.contract_surfaces.each do |surface|
          findings = contract_findings(surface)
          breaking = findings.select(&:breaking)
          next if breaking.empty?
          next if added_entries.any? { |entry| declares_breaking?(entry, surface) }

          @errors << "breaking: #{surface.key} has #{breaking.size} breaking change(s); add an entry with surfaces " \
                     "[#{surface.key}] that bumps the major version, or undo the change"
        end
      end

      def declares_breaking?(entry, surface)
        (!@config.surfaces? || entry.surfaces.include?(surface.key)) &&
          VersionBump.new(@config.versioning).level_for(entry) == :major
      end

      def contract_findings(surface)
        base_text = @diff.base_source.read(surface.contract.file)
        head_text = @diff.head_source.read(surface.contract.file)
        return [ contract_removed(surface) ] if base_text && head_text.nil?
        return [] unless base_text && head_text && base_text != head_text

        findings = Differs.resolve(surface.contract.differ, @config).call(base_text, head_text, { oasdiff: @oasdiff })
        findings.each { |finding| @notes << "#{surface.key}: #{finding}" }
        findings
      rescue Differs::Skipped => error
        @notes << "#{surface.key}: breaking-change diff skipped: #{error.message}"
        []
      end

      def contract_removed(surface)
        finding = Finding.new(subject: surface.contract.file, breaking: true, internal: false, message: "contract file removed")
        @notes << "#{surface.key}: #{finding}"
        finding
      end
  end
end
