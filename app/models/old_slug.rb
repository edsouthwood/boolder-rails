# An address a crag or crag group used to have. OldSlugsController sends visitors on to its
# address now. Points at the record, not the new slug, so later renames need no chain.
class OldSlug < ApplicationRecord
  belongs_to :record, polymorphic: true

  # The crag or group that used to be at this slug, if visitors can see it: redirecting to
  # an unpublished one would give away that it exists
  def self.visible_record(slug)
    record = find_by(slug: slug.to_s)&.record
    record if record.is_a?(Cluster) ? record.visible? : record&.published?
  end
end
