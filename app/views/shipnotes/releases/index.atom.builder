# frozen_string_literal: true

entries = @releases.flat_map { |release| release.entries.map { |entry| [ release, entry ] } }
updated = @releases.first ? Time.utc(*@releases.first.date.split("-").map(&:to_i)) : Time.at(0).utc

atom_feed(root_url: (@surface ? surface_releases_url(@surface.key) : root_url), id: "tag:#{request.host},2005:#{request.path}") do |feed|
  feed.title(@surface&.title || shipnotes_settings.title)
  feed.updated(updated)

  entries.each do |release, entry|
    published = Time.utc(*release.date.split("-").map(&:to_i))
    feed.entry(entry, id: "tag:#{request.host},2005:#{request.path}/#{entry.id}", url: shipnotes_entry_url(entry),
                      published: published, updated: published) do |item|
      item.title(entry.title)
      body = shipnotes_details(entry).map { |label, text| label ? "#{label}: #{text}" : text }.join("\n\n")
      item.content(simple_format(body), type: "html")
      item.author { |author| author.name(shipnotes_settings.title) }
    end
  end
end
