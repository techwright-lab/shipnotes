# frozen_string_literal: true

module Shipnotes
  class Config
    Error = Class.new(Shipnotes::Error)
    FILE = ".shipnotes.yml"
    KEYS = %w[directory fields rules surfaces triggers check versioning render publication require].freeze
    RESERVED_FIELDS = %w[id surfaces bump].freeze
    BUMP_VALUES = %w[major minor patch none].freeze

    Versioning = Data.define(:scheme, :release_id, :initial, :bump_field, :levels, :bump_surfaces, :files) do
      def semver? = scheme == "semver"
      def version_ids? = release_id == "version"
    end
    VersionFile = Data.define(:path, :pattern, :json) do
      def label = json ? "#{path} (#{json.join('.')})" : path
    end
    Rule = Data.define(:when, :require, :reject, :message)
    Render = Data.define(:output, :template, :title, :group_by, :headings, :details)
    Publication = Data.define(:audience_field, :public_values, :flag_field)
    CheckRules = Data.define(:require_entry, :ignore)

    DEFAULTS = {
      "directory" => "changelog",
      "fields" => {
        "title" => { "type" => "string", "required" => true, "description" => "One line that names the change" },
        "kind" => { "type" => "enum", "required" => true, "values" => %w[added changed deprecated removed fixed security] },
        "body" => { "type" => "text", "description" => "Details for the reader" }
      },
      "rules" => [],
      "surfaces" => {},
      "triggers" => [],
      "check" => { "require_entry" => "auto", "ignore" => [] },
      "versioning" => {
        "scheme" => "semver",
        "release_id" => "version",
        "initial" => "0.0.0",
        "bump" => {
          "field" => "kind",
          "levels" => { "removed" => "major", "added" => "minor", "changed" => "minor", "deprecated" => "minor",
                        "fixed" => "patch", "security" => "patch" }
        },
        "files" => []
      },
      "render" => { "output" => "CHANGELOG.md", "template" => nil, "title" => "Changelog", "group_by" => "kind",
                    "headings" => {}, "details" => [ "body" ] },
      "publication" => { "audience_field" => nil, "public_values" => [ "public" ], "flag_field" => nil },
      "require" => []
    }.freeze

    def self.load(root, path: nil)
      root = File.expand_path(root.to_s)
      path = File.expand_path(path || FILE, root)
      data = File.exist?(path) ? YamlFile.parse(File.read(path)) : {}
      raise Error, "#{FILE} must be a mapping" unless data.is_a?(Hash)

      new(root: root, data: data)
    rescue Psych::Exception => error
      raise Error, "#{FILE} is not valid YAML: #{error.message}"
    end

    attr_reader :root, :directory, :fields, :rules, :surfaces, :triggers, :check, :versioning, :render, :publication, :requires

    def initialize(root:, data: {})
      @root = File.expand_path(root.to_s)
      unknown = data.keys - KEYS
      raise Error, "unknown keys in #{FILE}: #{unknown.join(', ')}" if unknown.any?

      merged = merge(data)
      @directory = string!(merged["directory"], "directory").delete_suffix("/")
      @surfaces = build_surfaces(merged["surfaces"])
      @fields = build_fields(merged["fields"])
      @rules = build_rules(merged["rules"])
      @triggers = build_triggers(merged["triggers"])
      @check = build_check(merged["check"])
      @versioning = build_versioning(merged["versioning"], explicit_bump: data.dig("versioning", "bump").is_a?(Hash))
      @render = build_render(merged["render"], explicit_group: data["render"].is_a?(Hash) && data["render"].key?("group_by"))
      @publication = build_publication(merged["publication"])
      @requires = Array(merged["require"]).map { |item| string!(item, "require") }
    end

    def unreleased_dir = File.join(directory, "unreleased")
    def releases_dir = File.join(directory, "releases")
    def field(name) = fields[name.to_s]
    def surface(key) = surfaces[key.to_s]
    def surfaces? = surfaces.any?
    def contract_surfaces = surfaces.values.select(&:contract)

    private

      def merge(data)
        merged = DEFAULTS.merge(data)
        %w[check versioning render publication].each do |key|
          next unless data.key?(key)
          raise Error, "#{key} must be a mapping" unless data[key].is_a?(Hash)

          merged[key] = DEFAULTS[key].merge(data[key])
        end
        merged
      end

      def build_fields(data)
        raise Error, "fields must be a mapping" unless data.is_a?(Hash) && data.any?

        fields = data.to_h do |name, spec|
          raise Error, "field #{name} is reserved" if RESERVED_FIELDS.include?(name)

          [ name, build_field(name, spec) ]
        end
        if surfaces?
          fields["surfaces"] = Field.new(name: "surfaces", type: "list", required: true, values: surfaces.keys, default: nil,
                                         description: "Which surfaces the change touches")
        end
        fields["bump"] = Field.new(name: "bump", type: "enum", required: false, values: BUMP_VALUES, default: nil,
                                   description: "Override the version bump")
        fields
      end

      def build_field(name, spec)
        raise Error, "field #{name} must be a mapping" unless spec.is_a?(Hash)
        raise Error, "field #{name} has a bad name; use lowercase letters, digits and _" unless name.match?(/\A[a-z][a-z0-9_]*\z/)

        unknown = spec.keys - %w[type required values default description]
        raise Error, "field #{name} has unknown options: #{unknown.join(', ')}" if unknown.any?

        type = spec.fetch("type", "string")
        raise Error, "field #{name} type must be one of #{Field::TYPES.join(', ')}" unless Field::TYPES.include?(type)

        values = Array(spec["values"]).map(&:to_s)
        raise Error, "field #{name} is an enum and needs values" if type == "enum" && values.empty?

        Field.new(name: name, type: type, required: spec["required"] == true, values: values,
                  default: spec["default"], description: spec["description"])
      end

      def build_rules(data)
        raise Error, "rules must be a list" unless data.is_a?(Array)

        data.each_with_index.map do |rule, index|
          raise Error, "rules[#{index}] must be a mapping" unless rule.is_a?(Hash)

          unknown = rule.keys - %w[when require reject message]
          raise Error, "rules[#{index}] has unknown keys: #{unknown.join(', ')}" if unknown.any?

          condition = rule.fetch("when", {})
          reject = rule.fetch("reject", {})
          raise Error, "rules[#{index}].when must be a mapping" unless condition.is_a?(Hash)
          raise Error, "rules[#{index}].reject must be a mapping" unless reject.is_a?(Hash)

          names = condition.keys + Array(rule["require"]) + reject.keys
          missing = names.reject { |name| fields.key?(name) }
          raise Error, "rules[#{index}] names unknown fields: #{missing.join(', ')}" if missing.any?

          Rule.new(when: condition.transform_values { |value| Array(value).map(&:to_s) }, require: Array(rule["require"]),
                   reject: reject.transform_values { |value| Array(value).map(&:to_s) }, message: rule["message"])
        end
      end

      def build_surfaces(data)
        raise Error, "surfaces must be a mapping" unless data.is_a?(Hash)

        data.to_h do |key, spec|
          raise Error, "surface #{key} needs a lowercase slug key" unless key.match?(/\A[a-z0-9][a-z0-9_-]*\z/)
          raise Error, "surface key all is reserved" if key == "all"

          spec ||= {}
          raise Error, "surface #{key} must be a mapping" unless spec.is_a?(Hash)

          unknown = spec.keys - %w[title description paths exclude contract]
          raise Error, "surface #{key} has unknown keys: #{unknown.join(', ')}" if unknown.any?

          [ key, Surface.new(key: key, title: spec["title"] || key.tr("_-", "  ").capitalize, description: spec["description"],
                             paths: Array(spec["paths"]), exclude: Array(spec["exclude"]), contract: build_contract(key, spec["contract"])) ]
        end
      end

      def build_contract(key, spec)
        return nil if spec.nil?
        raise Error, "surface #{key} contract needs file and differ" unless spec.is_a?(Hash) && spec["file"] && spec["differ"]

        Surface::Contract.new(file: spec["file"].to_s, differ: spec["differ"].to_s)
      end

      def build_triggers(data)
        raise Error, "triggers must be a list" unless data.is_a?(Array)

        data.each_with_index.map do |trigger, index|
          raise Error, "triggers[#{index}] needs a pattern" unless trigger.is_a?(Hash) && trigger["pattern"]

          surface = trigger["surface"]
          raise Error, "triggers[#{index}] names unknown surface #{surface}" if surface && !surfaces.key?(surface)

          Trigger.new(name: trigger["name"] || "trigger #{index + 1}", pattern: regexp!(trigger["pattern"], "triggers[#{index}].pattern"),
                      paths: Array(trigger["paths"]), surface: surface)
        end
      end

      def build_check(data)
        mode = data["require_entry"]
        raise Error, "check.require_entry must be auto, always or surfaces" unless %w[auto always surfaces].include?(mode)
        raise Error, "check.require_entry is surfaces, but no surfaces are configured" if mode == "surfaces" && surfaces.empty?

        mode = surfaces.any? ? "surfaces" : "always" if mode == "auto"
        CheckRules.new(require_entry: mode, ignore: Array(data["ignore"]).map(&:to_s))
      end

      # The defaults point the bump and the grouping at `kind`. A project whose
      # own fields have no `kind` keeps working: only an explicit setting that
      # names a missing field is an error.
      def build_versioning(data, explicit_bump:)
        scheme = data["scheme"]
        release_id = data["release_id"]
        raise Error, "versioning.scheme must be semver or none" unless %w[semver none].include?(scheme)
        raise Error, "versioning.release_id must be version or date" unless %w[version date].include?(release_id)
        raise Error, "versioning.release_id must be date when scheme is none" if scheme == "none" && release_id == "version"
        raise Error, "versioning.initial must be a MAJOR.MINOR.PATCH version" unless Semver.valid?(data["initial"])

        bump = data["bump"] || {}
        levels = (bump["levels"] || {}).transform_values(&:to_s)
        bad = levels.values - Semver::LEVELS.map(&:to_s) - [ "none" ]
        raise Error, "versioning.bump.levels must map values to major, minor, patch or none" if bad.any?

        bump_field = bump["field"]
        bump_field = nil if !explicit_bump && !fields.key?(bump_field)
        raise Error, "versioning.bump.field names unknown field #{bump_field}" if bump_field && !fields.key?(bump_field)

        bump_surfaces = bump["surfaces"] && Array(bump["surfaces"])
        unknown = Array(bump_surfaces) - surfaces.keys
        raise Error, "versioning.bump.surfaces names unknown surfaces: #{unknown.join(', ')}" if unknown.any?

        Versioning.new(scheme: scheme, release_id: release_id, initial: data["initial"], bump_field: bump_field,
                       levels: levels, bump_surfaces: bump_surfaces, files: Array(data["files"]).each_with_index.map { |spec, index| build_version_file(spec, index) })
      end

      def build_version_file(spec, index)
        raise Error, "versioning.files[#{index}] needs a path" unless spec.is_a?(Hash) && spec["path"]
        raise Error, "versioning.files[#{index}] needs exactly one of pattern or json" unless spec.key?("pattern") ^ spec.key?("json")

        pattern = spec["pattern"] && regexp!(spec["pattern"], "versioning.files[#{index}].pattern")
        if pattern && !pattern.names.include?("version") && pattern.source !~ /\((?!\?)/
          raise Error, "versioning.files[#{index}].pattern needs a (?<version>...) group"
        end

        VersionFile.new(path: spec["path"].to_s, pattern: pattern, json: spec["json"]&.to_s&.split("."))
      end

      def build_render(data, explicit_group:)
        group_by = data["group_by"]
        group_by = nil if !explicit_group && !fields.key?(group_by)
        raise Error, "render.group_by names unknown field #{group_by}" if group_by && !fields.key?(group_by)

        details = Array(data["details"]).select { |name| fields.key?(name) }
        Render.new(output: data["output"], template: data["template"], title: data["title"].to_s, group_by: group_by,
                   headings: (data["headings"] || {}).transform_keys(&:to_s), details: details)
      end

      def build_publication(data)
        audience = data["audience_field"]
        flag = data["flag_field"]
        raise Error, "publication.audience_field names unknown field #{audience}" if audience && !fields.key?(audience)
        raise Error, "publication.flag_field names unknown field #{flag}" if flag && !fields.key?(flag)

        Publication.new(audience_field: audience, public_values: Array(data["public_values"]).map(&:to_s), flag_field: flag)
      end

      def regexp!(source, label)
        Regexp.new(source.to_s)
      rescue RegexpError => error
        raise Error, "#{label} is not a valid regular expression: #{error.message}"
      end

      def string!(value, label)
        raise Error, "#{label} must be a string" unless value.is_a?(String) && !value.strip.empty?

        value
      end
  end
end
