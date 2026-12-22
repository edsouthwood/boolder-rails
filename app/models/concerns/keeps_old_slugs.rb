# Remembers a crag's or group's slug when it changes, so links to the old address redirect
module KeepsOldSlugs
  extend ActiveSupport::Concern

  included do
    has_many :old_slugs, as: :record, dependent: :delete_all
    after_save :remember_old_slug, if: :saved_change_to_slug?
  end

  private

  def remember_old_slug
    # An address in use again (renamed back, or taken by another crag) must not redirect
    OldSlug.where(slug: slug).delete_all
    old_slugs.create!(slug: slug_before_last_save) if slug_before_last_save.present?
  end
end
