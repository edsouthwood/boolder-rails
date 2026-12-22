# One problem on an article's list: why it's there, and perhaps the writer's own photo.
class ArticleEntry < ApplicationRecord
  include VisitorPhoto
  has_visitor_photo :photo

  belongs_to :article, touch: true
  # Unset once the problem is deleted; the writer's words stay
  belongs_to :problem, optional: true

  LIMITS = { reason: 600, caption: 160, photo_credit: 100 }.freeze

  normalizes(*LIMITS.keys, with: ->(s) { s.strip.presence })
  LIMITS.each { |field, limit| validates field, length: { maximum: limit } }
  validates :problem_id, uniqueness: { scope: :article_id, message: "is already on your list" }, allow_nil: true
  validate :only_public_problems, if: :will_save_change_to_problem_id?
  validate :room_on_the_list, on: :create

  before_create -> { self.position = article.entries.maximum(:position).to_i + 1 }

  # On the public site now: it may have been hidden, unpublished or deleted since it was listed
  def public?
    problem.present? && problem.published? && !problem.hidden_from_public?
  end

  # Swaps places with the entry above (-1) or below (+1). False at the end of the list.
  def move!(direction)
    article.with_lock do
      list = article.entries.reload.to_a
      from = list.index(self)
      to = from + (direction.to_i.negative? ? -1 : 1)
      next false unless to.between?(0, list.size - 1)

      list[from], list[to] = list[to], list[from]
      list.each.with_index(1) { |entry, position| entry.update_columns(position: position) }
      true
    end
  end

  private

  def only_public_problems
    return if problem_id.nil? && persisted? # its problem was deleted

    errors.add(:problem, "isn't on the site") unless public?
  end

  def room_on_the_list
    errors.add(:base, "A list can have up to #{Article::ENTRIES.max} problems") if article && article.entries.count >= Article::ENTRIES.max
  end
end
