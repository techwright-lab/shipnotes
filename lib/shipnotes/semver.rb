# frozen_string_literal: true

module Shipnotes
  Semver = Data.define(:major, :minor, :patch, :pre)

  class Semver
    include Comparable

    PRE_ID = /(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)/
    PATTERN = /\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-(#{PRE_ID}(?:\.#{PRE_ID})*))?\z/
    LEVELS = %i[major minor patch].freeze

    def self.parse(value)
      match = value.to_s.match(PATTERN)
      raise Error, "#{value.inspect} is not a MAJOR.MINOR.PATCH version" unless match

      new(major: match[1].to_i, minor: match[2].to_i, patch: match[3].to_i, pre: match[4])
    end

    def self.valid?(value) = value.to_s.match?(PATTERN)

    # A pre-release lands on its core when the core already carries the level
    # (2.0.0-rc.1 -> 2.0.0 for major), else bumps as usual (1.1.0-rc.1 -> 2.0.0).
    def bump(level)
      return nil unless level
      return core if pre? && core_carries?(level)

      case level
      when :major then with(major: major + 1, minor: 0, patch: 0, pre: nil)
      when :minor then with(minor: minor + 1, patch: 0, pre: nil)
      when :patch then with(patch: patch + 1, pre: nil)
      else raise ArgumentError, "unknown bump level: #{level.inspect}"
      end
    end

    def pre? = !pre.nil?
    def core = with(pre: nil)

    def <=>(other)
      return nil unless other.is_a?(Semver)

      result = [ major, minor, patch ] <=> [ other.major, other.minor, other.patch ]
      return result unless result.zero?
      return 0 if pre == other.pre
      return 1 if pre.nil?
      return -1 if other.pre.nil?

      compare_pre(pre.split("."), other.pre.split("."))
    end

    def to_s = pre ? "#{major}.#{minor}.#{patch}-#{pre}" : "#{major}.#{minor}.#{patch}"

    private

      def core_carries?(level)
        case level
        when :major then minor.zero? && patch.zero?
        when :minor then patch.zero?
        else true
        end
      end

      def compare_pre(left, right)
        left.zip(right).each do |a, b|
          return 1 if b.nil?

          result = identifier_order(a, b)
          return result unless result.zero?
        end
        left.size <=> right.size
      end

      def identifier_order(a, b)
        numeric_a = a.match?(/\A\d+\z/)
        numeric_b = b.match?(/\A\d+\z/)
        return a.to_i <=> b.to_i if numeric_a && numeric_b
        return -1 if numeric_a
        return 1 if numeric_b

        a <=> b
      end
  end
end
