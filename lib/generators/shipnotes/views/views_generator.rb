# frozen_string_literal: true

require "rails/generators"

module Shipnotes
  module Generators
    class ViewsGenerator < ::Rails::Generators::Base
      VIEWS = File.expand_path("../../../../app/views", __dir__)
      PARTIALS = Dir[File.join(VIEWS, "shipnotes/releases/_*.html.erb")].map { |path| File.basename(path, ".html.erb").delete_prefix("_") }.sort.freeze

      source_root VIEWS
      namespace "shipnotes:views"
      desc "Copy the changelog views into app/views/shipnotes, where they override the engine's."

      class_option :only, type: :array, default: [], banner: "entry release",
                          desc: "Copy only these partials (#{PARTIALS.join(', ')}), or index, atom, styles"
      class_option :layout, type: :boolean, default: false, desc: "Also copy the standalone layout"

      def check_names
        unknown = options[:only] - PARTIALS - %w[index atom styles]
        raise Thor::Error, "unknown view: #{unknown.join(', ')} (choose from #{(PARTIALS + %w[index atom styles]).join(', ')})" if unknown.any?
      end

      def copy_views
        selected.each { |path| copy_file path, File.join("app/views", path) }
        copy_file "layouts/shipnotes/application.html.erb", "app/views/layouts/shipnotes/application.html.erb" if options[:layout]
      end

      private

        def selected
          all = { "index" => "shipnotes/releases/index.html.erb", "atom" => "shipnotes/releases/index.atom.builder",
                  "styles" => "shipnotes/_styles.html.erb" }
          PARTIALS.each { |name| all[name] = "shipnotes/releases/_#{name}.html.erb" }
          options[:only].empty? ? all.values : all.values_at(*options[:only])
        end
    end
  end
end
