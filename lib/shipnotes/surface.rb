# frozen_string_literal: true

module Shipnotes
  Surface = Data.define(:key, :title, :description, :paths, :exclude, :contract)

  class Surface
    Contract = Data.define(:file, :differ)
    GLOB = /[*?\[{]/
    FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB | File::FNM_DOTMATCH

    # A glob ending in "/**" means everything below, and a plain path means
    # the file itself or anything under that directory.
    def self.glob_match?(pattern, path)
      pattern = pattern.delete_prefix("./")
      return path == pattern || path.start_with?("#{pattern.chomp('/')}/") unless pattern.match?(GLOB)

      pattern = "#{pattern}/*" if pattern.end_with?("/**")
      File.fnmatch?(pattern, path, FLAGS)
    end

    def match?(path)
      return true if contract && contract.file == path
      return false if exclude.any? { |pattern| self.class.glob_match?(pattern, path) }

      paths.any? { |pattern| self.class.glob_match?(pattern, path) }
    end
  end

  Trigger = Data.define(:name, :pattern, :paths, :surface) do
    def path_match?(path) = paths.empty? || paths.any? { |pattern| Surface.glob_match?(pattern, path) }
  end
end
