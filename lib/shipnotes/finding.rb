# frozen_string_literal: true

module Shipnotes
  Finding = Data.define(:subject, :breaking, :internal, :message) do
    def to_s = "#{breaking ? 'BREAKING' : 'change'}#{internal ? ' [internal]' : ''} #{subject}: #{message}"
  end
end
