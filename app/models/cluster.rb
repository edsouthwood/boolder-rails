# A crag group: several crags (areas) shown together under one name, such as Bovey Woods.
# Each crag keeps its own page, parking and offline download; the group only links them.
# Its page lives at /dartmoor/<slug>, beside the crags' own pages, so a slug may not be one
# a crag already uses (and Area checks the other way round).
class Cluster < ApplicationRecord
  include KeepsOldSlugs

  has_many :areas, dependent: :nullify

  audited

  # Paths under /dartmoor that aren't a crag or a group
  RESERVED_SLUGS = %w[circuits problems levels].freeze

  # What an address may look like (Area uses these too)
  SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/
  SLUG_FORMAT_MESSAGE = "can only use lower-case letters, numbers and single dashes"

  normalizes :name, :description, with: ->(s) { s.strip.presence }
  normalizes :slug, with: ->(s) { s.strip.downcase.presence }

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT, message: SLUG_FORMAT_MESSAGE }
  validates :slug, exclusion: { in: RESERVED_SLUGS, message: "is used by another page" }
  validate :slug_not_used_by_an_area

  # Groups visitors can see: those with at least one published crag
  scope :visible, -> { where(id: Area.published.where.not(cluster_id: nil).select(:cluster_id)) }

  # The saved slug, so a form re-shown after a rejected new slug still posts to this group
  def to_param
    persisted? ? slug_in_database : slug
  end

  def published_areas
    areas.published.sort_by { |a| I18n.transliterate(a.name) }
  end

  def visible?
    areas.published.exists?
  end

  # The box around every published crag in the group, in the shape Area#serialized_bounds
  # uses, or nil when none of them has anything mapped yet
  def serialized_bounds
    boxes = areas.published.map(&:bounds).select { |b| b[:south_west] && b[:north_east] }
    return nil if boxes.empty?

    {
      south_west: { lat: boxes.map { |b| b[:south_west].lat }.min, lng: boxes.map { |b| b[:south_west].lon }.min },
      north_east: { lat: boxes.map { |b| b[:north_east].lat }.max, lng: boxes.map { |b| b[:north_east].lon }.max }
    }
  end

  private

  def slug_not_used_by_an_area
    errors.add(:slug, "is already a crag's address") if slug.present? && Area.where("LOWER(slug) = ?", slug.downcase).exists?
  end
end
