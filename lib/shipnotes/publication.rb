# frozen_string_literal: true

module Shipnotes
  # The read side for anything that shows the changelog to people: the Rails
  # engine, a rendered CHANGELOG.md, or an app's own page.
  class Publication
    def initialize(config, repository: Repository.new(config), flag_enabled: nil)
      @config = config
      @repository = repository
      @flag_enabled = flag_enabled
    end

    # Newest first. Releases with no public entry for the surface are left out.
    def releases(surface: nil)
      keys = surface && Array(surface).map(&:to_s)
      @repository.releases.reverse.filter_map do |release|
        entries = public_entries(release.entries)
        entries = entries.select { |entry| (entry.surfaces & keys).any? } if keys
        release.with(entries: entries) if entries.any?
      end
    end

    def entries(surface: nil) = releases(surface: surface).flat_map(&:entries)

    def public_entries(entries) = entries.select { |entry| public?(entry) }

    # An entry without an audience takes the field's default; with no default
    # it stays unpublished, since leaking an internal note is the worse mistake.
    def public?(entry)
      field = @config.publication.audience_field
      return true if field.nil?

      value = Field.blank?(entry[field]) ? @config.field(field).default : entry[field]
      @config.publication.public_values.include?(value.to_s)
    end

    # An entry behind a feature flag that is still off has shipped as code but
    # not to users yet.
    def status(entry)
      flag = @config.publication.flag_field && entry[@config.publication.flag_field]
      return "released" if Field.blank?(flag) || @flag_enabled.nil?

      @flag_enabled.call(flag.to_s) ? "released" : "pending"
    end
  end
end
