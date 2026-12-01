# frozen_string_literal: true

require "tmpdir"

module Shipnotes
  module Differs
    # Runs oasdiff (https://github.com/oasdiff/oasdiff). Operations marked
    # `x-internal: true` are still reported, labelled internal.
    module Openapi
      module_function

      def call(base, head, options = {})
        oasdiff = options[:oasdiff] || ENV["OASDIFF"] || executable("oasdiff")
        raise Skipped, "oasdiff not found (install it, set OASDIFF or pass --oasdiff)" unless oasdiff

        Dir.mktmpdir("shipnotes-oasdiff") do |dir|
          File.write(File.join(dir, "base.json"), base)
          File.write(File.join(dir, "head.json"), head)
          output, error, status = begin
            Open3.capture3(oasdiff, "breaking", "base.json", "head.json", "--format", "json", chdir: dir)
          rescue SystemCallError => failure
            raise Error, "oasdiff could not run (#{oasdiff}): #{failure.message}"
          end
          raise Error, "oasdiff failed: #{error.strip}" unless status.success?

          internal = internal_operation_ids(base) | internal_operation_ids(head)
          JSON.parse(output.strip.empty? ? "[]" : output).map do |item|
            Finding.new(subject: "#{item['operation']} #{item['path']}", breaking: item["level"].to_i >= 3,
                        internal: internal.include?(item["operationId"]), message: item["text"].to_s)
          end
        end
      end

      def internal_operation_ids(text)
        document = begin
          JSON.parse(text)
        rescue JSON::ParserError
          YAML.safe_load(text)
        end
        return [] unless document.is_a?(Hash)

        document.fetch("paths", {}).values.flat_map { |item| item.is_a?(Hash) ? item.values : [] }
          .select { |operation| operation.is_a?(Hash) && operation["x-internal"] }
          .map { |operation| operation["operationId"] }
      rescue Psych::Exception
        []
      end

      def executable(name)
        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, name) }
          .find { |path| File.file?(path) && File.executable?(path) }
      end
    end
  end
end
