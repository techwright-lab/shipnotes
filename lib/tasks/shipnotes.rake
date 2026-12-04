# frozen_string_literal: true

namespace :shipnotes do
  desc "Copy the changelog views into app/views/shipnotes (ONLY=entry,release LAYOUT=1 FORCE=1)"
  task :views do
    require "generators/shipnotes/views/views_generator"

    args = []
    args.push("--only", *ENV["ONLY"].split(",").map(&:strip)) if ENV["ONLY"]
    args << "--layout" if ENV["LAYOUT"]
    args << "--force" if ENV["FORCE"]
    Shipnotes::Generators::ViewsGenerator.start(args, destination_root: Rails.root)
  end
end
