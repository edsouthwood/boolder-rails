require "csv"

# Problem descriptions as a spreadsheet: an area's problems go out as a CSV, the admin
# writes descriptions in Excel or Google Sheets, and the same file comes back in.
#
# Rows are matched by the id column, never by name. Only the description column is read
# back; the rest is there so people can tell the problems apart. A blank description
# leaves the saved one alone, so a half-filled or sorted sheet can't wipe anything.
class ProblemDescriptionsCsv
  HEADERS = %w[id boulder name grade sit_start hidden description].freeze
  # Excel runs a cell starting with one of these as a formula, so the export puts a ' in
  # front and the import takes it off again.
  FORMULA_START = /\A[=+\-@\t\r]/
  MAX_BYTES = 2.megabytes

  Change = Data.define(:problem, :from, :to)
  Skipped = Data.define(:line, :reason)

  class Error < StandardError; end

  def self.export(area)
    problems = area.problems.left_joins(:boulder).includes(:boulder)
      .order(Arel.sql("boulders.name NULLS LAST, problems.name NULLS LAST, problems.id"))

    # The byte-order mark makes Excel read the file as UTF-8 (accents, curly quotes).
    "﻿" + CSV.generate do |csv|
      csv << HEADERS
      problems.each do |problem|
        csv << [ problem.id, problem.boulder&.name, problem.name, problem.grade_label, problem.sit_start, problem.hidden,
                 problem.description ].map { |value| escape(value) }
      end
    end
  end

  def self.filename(area)
    "#{area.slug}-problem-descriptions.csv"
  end

  def self.escape(value)
    value.is_a?(String) && value.match?(FORMULA_START) ? "'#{value}" : value
  end

  def self.unescape(value)
    value.start_with?("'") && value[1..].match?(FORMULA_START) ? value[1..] : value
  end

  # Reads an uploaded file's bytes as UTF-8 text. Excel often saves CSV as Windows-1252,
  # so anything that isn't valid UTF-8 is read as that instead.
  def self.read_text(bytes)
    raise Error, "That file is more than #{MAX_BYTES / 1.megabyte} MB." if bytes.bytesize > MAX_BYTES

    text = bytes.dup.force_encoding(Encoding::UTF_8)
    text = bytes.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless text.valid_encoding?
    text.delete_prefix("﻿")
  end

  attr_reader :area, :changes, :skipped, :unchanged

  def initialize(area, text)
    @area = area
    @changes = []
    @skipped = []
    @unchanged = 0
    plan(text.to_s)
  end

  # Saves the changes whose problem ids are in only (all of them when nil), as one
  # transaction. Returns how many were saved.
  def apply!(only: nil)
    chosen = only ? changes.select { |change| only.map(&:to_i).include?(change.problem.id) } : changes
    Problem.transaction do
      chosen.each { |change| change.problem.update!(description: change.to) }
    end
    chosen.size
  end

  private

  def plan(text)
    rows = CSV.parse(text, headers: true, col_sep: separator(text), skip_blanks: true,
      header_converters: ->(header) { header.to_s.strip.downcase })
    headers = rows.headers.compact
    unless headers.include?("id") && headers.include?("description")
      raise Error, "The file needs an id column and a description column (download the spreadsheet to get them)."
    end

    problems = area.problems.where(id: rows.filter_map { |row| row["id"].to_s.strip.presence&.to_i }).index_by(&:id)
    seen = {}

    rows.each.with_index(2) do |row, line|
      id = row["id"].to_s.strip
      description = clean(row["description"])
      next if id.empty? && description.nil? # a spare row

      problem = problems[id.to_i] if id.match?(/\A\d+\z/)
      if problem.nil?
        @skipped << Skipped.new(line, id.empty? ? "no id" : "no problem ##{id} in #{area.name}")
      elsif seen[problem.id]
        @skipped << Skipped.new(line, "problem ##{problem.id} is already on line #{seen[problem.id]}")
      else
        seen[problem.id] = line
        if description.nil? || description == clean(problem.description, unescape: false).to_s
          @unchanged += 1
        else
          @changes << Change.new(problem, problem.description, description)
        end
      end
    end
  rescue CSV::MalformedCSVError => e
    raise Error, "That file isn't a readable CSV (#{e.message})."
  end

  # European Excel saves with semicolons.
  def separator(text)
    header = text.lines.first.to_s
    header.count(";") > header.count(",") ? ";" : ","
  end

  # Line breaks saved from a browser form are \r\n; a spreadsheet's are \n.
  def clean(value, unescape: true)
    value = value.to_s.gsub("\r\n", "\n").tr("\r", "\n").strip
    return nil if value.empty?

    unescape ? self.class.unescape(value) : value
  end
end
