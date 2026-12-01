# frozen_string_literal: true

module Shipnotes
  Entry = Data.define(:id, :data)

  class Entry
    SLUG = /\A[a-z0-9][a-z0-9-]*\z/

    def self.from_h(hash)
      new(id: hash.fetch("id").to_s, data: hash.except("id"))
    end

    def [](name) = data[name.to_s]
    def title = data["title"].to_s
    def surfaces = Array(data["surfaces"])
    def to_h = { "id" => id }.merge(data)
  end
end
