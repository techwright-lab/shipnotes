# frozen_string_literal: true

module Shipnotes
  Release = Data.define(:id, :date, :version, :entries)

  class Release
    DATE_ID = /\A(\d{4})\.(\d{2})\.(\d{2})\.(\d+)\z/

    def self.from_h(hash)
      new(id: hash.fetch("release").to_s, date: hash.fetch("date").to_s, version: hash["version"]&.to_s,
          entries: hash.fetch("entries").map { |entry| Entry.from_h(entry) })
    end

    def self.sort_key(release)
      if (match = release.id.match(DATE_ID))
        [ release.date, 0, match[4].to_i ]
      elsif Semver.valid?(release.id)
        [ release.date, 1, Semver.parse(release.id) ]
      else
        [ release.date, 2, release.id ]
      end
    end

    def includes_entry?(entry_id) = entries.any? { |entry| entry.id == entry_id }

    def to_h
      hash = { "release" => id, "date" => date }
      hash["version"] = version if version
      hash.merge("entries" => entries.map(&:to_h))
    end
  end
end
