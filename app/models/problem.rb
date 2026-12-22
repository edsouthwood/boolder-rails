class Problem < ApplicationRecord
  include PgSearchable

  init_pg_searchable

  belongs_to :circuit, optional: true
  belongs_to :area
  has_many :lines, dependent: :destroy
  has_many :topos, through: :lines
  has_many :children, class_name: "Problem", foreign_key: "parent_id"
  belongs_to :parent, class_name: "Problem", optional: true
  belongs_to :bleau_problem, foreign_key: "bleau_info_id", optional: true
  belongs_to :boulder, optional: true
  has_many :contribution_requests
  has_many :contributions
  has_many :article_entries, dependent: :nullify

  audited except: [ :has_line, :ascents, :ratings, :ratings_average, :popularity, :featured ], associated_with: :import
  attr_accessor :import # used by audited associated_with: :import

  # A newly located problem with no boulder belongs to the outline it sits on
  before_save :fill_boulder_from_location, if: -> { boulder_id.nil? && location.present? && will_save_change_to_location? }
  validate :boulder_in_same_area
  validate :location_input_valid
  validates :location, in_great_britain: true

  # Moving a problem any other way (dragged on the map, typed in, from a contribution)
  # places it by hand, so it's no longer an estimate (see Topo#estimate_location!)
  before_save -> { self.location_estimated = false },
    if: -> { location_estimated? && will_save_change_to_location? && !will_save_change_to_location_estimated? && !@moving_estimate }

  # Moves an estimated location to a new estimate (its boulder's outline moved), keeping it
  # flagged as an estimate
  def move_estimate!(point)
    @moving_estimate = true
    update(location: point)
  ensure
    @moving_estimate = false
  end

  # Keep topos.boulder_id / position in step with where problems sit (old and new spot)
  after_save -> { Boulder.recompute_topos_later(points: saved_change_to_location) }, if: :saved_change_to_location?
  after_destroy -> { Boulder.recompute_topos_later(points: [ location ]) }

  # OS grid reference: eight figures (10m) for an exact pin, six (100m) for an estimate, so an
  # estimated position doesn't look precise. Costs one query; for pages, not lists.
  def grid_reference
    GridReference.from_point(location, digits: location_estimated? ? 6 : 8)
  end

  def lat
    location&.lat
  end

  def lon
    location&.lon
  end

  # Latitude and longitude as typed (admin problem form, bulk upload). The location only
  # changes once both have been given: two numbers move it, two blanks remove it, and
  # anything else leaves it alone and fails validation (see location_input_valid).
  def lat=(value)
    @lat_input = value.presence
    @lat_given = true
    rebuild_location
  end

  def lon=(value)
    @lon_input = value.presence
    @lon_given = true
    rebuild_location
  end

  include CheckConflicts

  STEEPNESS_VALUES = %w[wall slab overhang roof traverse other]
  # Simplified grades for display and new entry (sub-6a uses number only)
  DISPLAY_GRADE_VALUES = %w[
    1 1+
    2 2+
    3 3+
    4 4+
    5 5+
    6a 6a+ 6b 6b+ 6c 6c+
    7a 7a+ 7b 7b+ 7c 7c+
    8a 8a+ 8b 8b+ 8c 8c+
    9a 9a+ 9b 9b+ 9c 9c+
  ]

  # Full list including legacy detailed sub-6a grades for backward compatibility
  GRADE_VALUES = DISPLAY_GRADE_VALUES + %w[
    1a 1a+ 1b 1b+ 1c 1c+
    2a 2a+ 2b 2b+ 2c 2c+
    3a 3a+ 3b 3b+ 3c 3c+
    4a 4a+ 4b 4b+ 4c 4c+
    5a 5a+ 5b 5b+ 5c 5c+
  ]
  LANDING_VALUES = %w[easy medium hard]
  LETTER_BIS = "b"
  LETTER_TER = "t"
  LETTER_QUATER = "q"
  LETTERS = { LETTER_BIS => "bis", LETTER_TER => "ter", LETTER_QUATER => "quater" }
  LETTER_START = "D"

  normalizes :name, :circuit_number, :circuit_letter, with: ->(s) { s.strip.presence }

  validates :steepness, inclusion: { in: STEEPNESS_VALUES }
  validates :grade, inclusion: { in: GRADE_VALUES }, allow_blank: true
  validates :landing, inclusion: { in: LANDING_VALUES }, allow_blank: true
  validates :bleau_info_id, uniqueness: true, allow_blank: true
  validate :validate_circuit_letter
  validates :circuit_number, uniqueness: { scope: [ :circuit_letter, :circuit_id ] }, allow_nil: true
  validates :circuit_letter, uniqueness: { scope: [ :circuit_number, :circuit_id ] }, allow_nil: true
  validates :circuit_letter, inclusion: { in: LETTERS.keys }, allow_blank: true
  validate :validate_circuit_fields
  validate :validate_parent

  Circuit::COLOR_VALUES.each do |color|
    scope color, -> { joins(:circuit).where(circuits: { color: color }) }
  end

  # Grades compare as text, so the top of the range is the next plain grade: "5" and "4+"
  # sort between "4a" and "5a", and an upper bound of "5a" counted them in level 4 (and "4+" in
  # level 3) as well as their own
  scope :level, ->(i) {
    tap { raise unless i.in?(1..8) }
    where("(grade >= ? AND grade < ?) OR grade IN (?)", "#{i}a", "#{i + 1}", [ "#{i}", "#{i}+" ])
  }
  scope :significant_ascents, -> { where("ascents >= ?", 20) }
  scope :exclude_bis, -> { where(circuit_letter: [ nil, "" ]) }
  # Problems whose name, grade or sit start differ from their bleau.info source
  scope :bleau_name_mismatch,  -> { joins(:bleau_problem).where("problems.name IS DISTINCT FROM bleau_problems.name") }
  scope :bleau_grade_mismatch, -> { joins(:bleau_problem).where("problems.grade IS DISTINCT FROM bleau_problems.grade") }
  scope :bleau_sit_start_mismatch, -> { joins(:bleau_problem).where("problems.sit_start IS DISTINCT FROM bleau_problems.sit_start") }

  # Sit-start mismatches worth fixing: names ending "(assis)" are sit starts whatever bleau.info says
  def self.bleau_sit_start_mismatches
    bleau_sit_start_mismatch.reject { |p| p.sit_start && p.name&.include?("assis)") }
  end

  scope :with_location, -> { where.not(location: nil) }
  # Hidden problems are kept for later but left off the public site and admin to-do lists
  # Not on a boulder that's been hidden ("Hide boulder")
  scope :on_shown_boulder, -> {
    where("problems.boulder_id IS NULL OR NOT EXISTS (SELECT 1 FROM boulders hb WHERE hb.id = problems.boulder_id AND hb.hidden)")
  }
  # On the public site: not hidden itself, and not on a hidden boulder
  scope :shown, -> { where(hidden: false).on_shown_boulder }
  scope :without_location, -> { where(location: nil) }
  scope :with_line, -> { where(has_line: true) }
  scope :without_line, -> { where(has_line: false) }
  scope :without_line_only, -> { where(has_line: false).with_location }
  scope :complete, -> { where(has_line: true).with_location }
  scope :incomplete, -> { where("problems.has_line = FALSE OR problems.location IS NULL") }
  scope :without_contribution_request, -> { left_joins(:contribution_requests).where(contribution_requests: { id: nil }) }
  scope :with_unpublished, ->(include_unpublished = false) { include_unpublished ? all : joins(:area).where(areas: { published: true }).where.not(location: nil).shown }

  def geolocation
    { lat: location&.lat || 0.0, lng: location&.lon || 0.0 }
  end

  def area_name
    area.name
  end

  def published?
    area.published && location.present?
  end

  def to_param
    [ id, name&.parameterize ].compact.join("-")
  end

  def name_with_fallback
    if name.present?
      name
    elsif circuit_number == LETTER_START && circuit.id
      [ circuit.name, I18n.t("problem.start") ].join(" ")
    elsif circuit_number.present? && circuit.id
      [ circuit.name, circuit_number.to_s, LETTERS.fetch(circuit_letter, nil) ].join(" ")
    else
      I18n.t("problem.no_name")
    end
  end

  def name_debug
    circuit_debug = nil
    if circuit_number.present? && circuit.id
      circuit_debug = [ circuit.name, circuit_number.to_s, LETTERS.fetch(circuit_letter, nil) ].join(" ")
    end

    [ circuit_debug, name ].compact.join(" ")
  end

  def circuit_number_simplified
    circuit_letter.present? ? nil : circuit_number
  end

  def circuit_id_simplified
    circuit_letter.present? ? nil : circuit&.id
  end

  def bis
    LETTERS.keys.map { |letter| Problem.where(circuit_id: circuit_id).where(circuit_number: circuit_number.to_i, circuit_letter: letter).first }.compact
  end

  def main
    Problem.where(circuit_id: circuit_id).where(circuit_number: circuit_number.to_i, circuit_letter: [ nil, "" ]).first
  end

  # A grade as people read it: Font grades take capitals ("6a+" → "6A+"). Stored grades, filter
  # values and JSON stay lowercase; use this only for text on a page. Nil when there's no grade.
  def self.grade_label(grade)
    grade.presence&.upcase
  end

  def grade_label
    self.class.grade_label(grade)
  end

  # The stored grades a display grade stands for when browsing by grade. Simplified sub-6a
  # grades also take in the legacy detailed ones: 4 covers 4a–4b, 4+ covers 4b+–4c+.
  def self.grades_matching(display_grade)
    return [] unless DISPLAY_GRADE_VALUES.include?(display_grade)

    number, plus = display_grade.match(/\A(\d)(\+)?\z/)&.captures
    return [ display_grade ] unless number

    plus ? [ display_grade, "#{number}b+", "#{number}c", "#{number}c+" ] : [ display_grade, "#{number}a", "#{number}a+", "#{number}b" ]
  end

  # Sortable number for a grade, slotting simplified sub-6a grades ("4", "4+") in among the
  # detailed ones ("4a".."4c+"): 4a < 4 < 4+ < 4b < 4c. Nil for a blank or unknown grade.
  def self.grade_rank(grade)
    match = grade.to_s.strip.downcase.match(/\A(\d)([abc])?(\+)?\z/)
    return unless match

    number, letter, plus = match.captures
    number.to_i + (letter ? { "a" => 0, "b" => 0.34, "c" => 0.67 }[letter] : 0.2) + (plus ? 0.15 : 0)
  end

  def enumerable_circuit_number
    boost = { LETTER_BIS => 0.1, LETTER_TER => 0.2, LETTER_QUATER => 0.3 }
    circuit_number.to_i + boost.fetch(circuit_letter, 0)
  end

  def next
    if circuit_number.present?
      Problem.where(circuit_id: circuit_id).where(circuit_number: (circuit_number.to_i + 1), circuit_letter: [ nil, "" ]).first
    end
  end

  def previous
    if circuit_number.present?
      if circuit_number == "1"
        Problem.where(circuit_id: circuit_id).where(circuit_number: LETTER_START).first
      else
        Problem.where(circuit_id: circuit_id).where(circuit_number: (circuit_number.to_i - 1), circuit_letter: [ nil, "" ]).first
      end
    end
  end

  # Left off the public site: hidden itself, or on a hidden boulder (the `shown` scope's rule)
  def hidden_from_public?
    hidden || !!boulder&.hidden
  end

  def variants
    if parent
      ([ parent ] + parent.children - [ self ]).reject(&:hidden_from_public?)
    else
      children.shown
    end
  end

  # # FIXME: document & test
  # def risk_score
  #   return nil unless height && landing

  #   # FIXME: use a default value
  #   mapping = { "easy" => 0, "medium" => 3, "hard" => 10 }

  #   (mapping[landing] * [(height - 2), 0].max).round(1)
  # end


  def update_has_line
    update(has_line: lines.published.with_coordinates.any?)
  end

  private

  def fill_boulder_from_location
    self.boulder_id = Boulder.placed.where(area_id: area_id).containing(location).order(:id).pick(:id)
  end

  def boulder_in_same_area
    errors.add(:boulder, "must be in the same area") if boulder && boulder.area_id != area_id
  end

  def rebuild_location
    @location_input_error = nil
    return unless @lat_given && @lon_given
    return self.location = nil if @lat_input.nil? && @lon_input.nil?

    lat = coordinate(@lat_input, 90)
    lon = coordinate(@lon_input, 180)
    if lat && lon
      self.location = FACTORY.point(lon, lat)
    elsif @lat_input.nil? || @lon_input.nil?
      @location_input_error = "Latitude and longitude go together: fill in both, or clear both to remove the location"
    elsif lat.nil?
      @location_input_error = "Latitude must be a number between -90 and 90, like 50.5712 (not \"#{@lat_input}\")"
    else
      @location_input_error = "Longitude must be a number between -180 and 180, like -3.9341 (not \"#{@lon_input}\")"
    end
  end

  # "50,6", "abc", "NaN" and out-of-range values are nil, not a silent 50.0 or 0.0
  def coordinate(input, limit)
    input = input.strip if input.is_a?(String)
    return if input.is_a?(String) && !input.match?(/\A[-+]?\d+(\.\d+)?(e[-+]?\d+)?\z/i)

    number = Float(input, exception: false)
    number if number&.finite? && number.abs <= limit
  end

  def location_input_valid
    errors.add(:base, @location_input_error) if @location_input_error
  end

  def validate_circuit_fields
    if circuit_number.present? != circuit_id.present?
      errors.add(:base, "Both circuit number and circuit_id must be present or absent")
    end
  end

  def validate_parent
    if parent_id && parent_id == id
      errors.add(:parent_id, "cannot be equal to problem_id")
    end

    if parent && parent.area_id != area_id
      errors.add(:parent_id, "cannot have a different area_id")
    end

    if parent && parent.parent_id
      errors.add(:parent_id, "cannot be a parent itself")
    end
  end

  def validate_circuit_letter
    return if circuit_number.blank? || circuit_number == LETTER_START
    if circuit_number.to_i < 1
      errors.add(:circuit_number, "must be a number or D (for Départ)")
    end
  end
end
