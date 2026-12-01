# frozen_string_literal: true

module Shipnotes
  class VersionBump
    def initialize(versioning)
      @versioning = versioning
    end

    # An explicit `bump` on the entry wins over the field mapping and over the
    # surface filter.
    def level_for(entry)
      explicit = entry["bump"]
      return explicit == "none" ? nil : explicit.to_sym if explicit
      return nil if @versioning.bump_surfaces && (entry.surfaces & @versioning.bump_surfaces).empty?
      return nil unless @versioning.bump_field

      levels = Array(entry[@versioning.bump_field]).filter_map { |value| @versioning.levels[value.to_s] }
      Semver::LEVELS.find { |level| levels.include?(level.to_s) }
    end

    def level(entries)
      levels = entries.map { |entry| level_for(entry) }
      Semver::LEVELS.find { |level| levels.include?(level) }
    end

    # Version-named releases need a new version every time, so they take at
    # least a patch.
    def next_version(current, entries)
      level = level(entries)
      level ||= :patch if @versioning.version_ids?
      Semver.parse(current).bump(level)&.to_s
    end
  end
end
