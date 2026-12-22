# A guest's list article ("Dartmoor's best sandbags"): a few words and an ordered list of
# problems (ArticleEntry). The writer has no account; the token in their private link is
# their only key, and it only changes a draft. Text is plain, never HTML.
class Article < ApplicationRecord
  include VisitorPhoto
  has_visitor_photo :cover

  has_secure_token :token, length: 36
  has_many :entries, -> { order(:position, :id) }, class_name: "ArticleEntry", dependent: :destroy, inverse_of: :article

  # Not the token (it's a key), nor the text, which saves itself every few seconds
  audited only: [ :state, :slug, :link_disabled_at ]

  STATES = %w[draft submitted published].freeze
  LIMITS = { title: 80, summary: 200, intro: 1500, closing: 600, writer_name: 100, writer_bio: 160, writer_email: 200, writer_note: 1000 }.freeze
  # What the writer may change through their link
  WRITER_FIELDS = LIMITS.keys.freeze
  ENTRIES = (3..20)
  # Addresses under /articles that belong to other pages
  RESERVED_SLUGS = %w[beginners-guide top-areas].freeze

  STATES.each do |name|
    scope name, -> { where(state: name) }
    define_method(:"#{name}?") { state == name }
  end

  normalizes(*WRITER_FIELDS, :moderator_note, with: ->(s) { s.strip.presence })

  validates :state, inclusion: { in: STATES }
  validates :writer_name, presence: true
  LIMITS.each { |field, limit| validates field, length: { maximum: limit } }
  validates :writer_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  def link_enabled? = link_disabled_at.nil?

  def display_title = title.presence || "Untitled article"

  # The entries readers see: a problem hidden or deleted since is left out
  def public_entries
    entries.includes(photo_attachment: :blob, problem: [ :area, :boulder, :circuit ]).select(&:public?)
  end

  # What still has to be done before it can be sent in, in the writer's words. Drafts save
  # with any of it missing.
  def missing_parts
    parts = []
    parts << "Add a title" if title.blank?
    parts << "Add a one-sentence summary" if summary.blank?
    parts << "Write an introduction" if intro.blank?
    parts << "List at least #{ENTRIES.min} problems (you have #{entries.size})" if entries.size < ENTRIES.min
    entries.each.with_index(1) do |entry, number|
      if !entry.public?
        parts << "Problem #{number} is no longer on the site: remove it"
      elsif entry.reason.blank?
        parts << "Say why #{entry.problem.name_with_fallback} is on the list"
      end
    end
    parts
  end

  # The writer sends it in, which locks it for them. False if it wasn't a finished draft.
  def submit!
    with_lock do
      next false unless draft? && missing_parts.empty?

      update!(state: "submitted", submitted_at: Time.current, rights_confirmed_at: Time.current)
    end
  end

  # What was sent in goes public. The address is set the first time, then stays. False if it
  # isn't waiting for review, or isn't finished (a problem may have gone since).
  def publish!(reviewed_by:)
    with_lock do
      next false unless submitted? && missing_parts.empty?

      update!(state: "published", slug: slug || unused_slug, published_at: published_at || Time.current,
              reviewed_by: reviewed_by, moderator_note: nil)
    end
  end

  # Back to the writer as a draft, with a note
  def send_back!(reviewed_by:, note:)
    with_lock { submitted? && update!(state: "draft", reviewed_by: reviewed_by, moderator_note: note) }
  end

  # Off the site, as a draft again
  def unpublish!(reviewed_by:)
    with_lock { published? && update!(state: "draft", reviewed_by: reviewed_by) }
  end

  # The picture for lists and shared links: the cover, else the first of the writer's
  # photos, else the first problem's topo. Nil if there's none.
  def main_photo
    return cover.variant(:large) if cover.attached?

    own = public_entries.find { |entry| entry.photo.attached? }
    return own.photo.variant(:large) if own

    public_entries.lazy.filter_map { |entry| entry.problem.lines.published.first }.first&.topo&.display_photo
  end

  # A new address for the writer; the old one stops working
  def replace_link!
    self.link_disabled_at = nil
    self.token = self.class.generate_unique_secure_token(length: 36)
    save!
  end

  private

  def unused_slug
    base = title.delete("'’").parameterize.presence || "article"
    candidates = [ base ].chain((2..).lazy.map { |n| "#{base}-#{n}" })
    candidates.find { |slug| RESERVED_SLUGS.exclude?(slug) && !Article.exists?(slug: slug) }
  end
end
