class AreasController < ApplicationController
  include CountsPageViews
  count_page_views(:area, only: :show) { { area: @area } }

  def index
    # see https://guides.rubyonrails.org/caching_with_rails.html#avoid-caching-instances-of-active-record-objects
    @popular_areas_ids = Area.published.any_tags(:popular).pluck(:id).shuffle

    @areas_with_count = Area.published.sort_by { |a| I18n.transliterate(a.name) }
    @crag_list = crag_list(@areas_with_count)
  end

  def levels
    # see https://guides.rubyonrails.org/caching_with_rails.html#avoid-caching-instances-of-active-record-objects
    @beginner_areas_ids = Area.beginner_friendly.pluck(:id)

    @areas_with_count = Area.published.map { |area| [ area, area.problems.shown.with_location.count ] }.sort { |a, b| b.second <=> a.second }
  end

  def show
    @area = Area.find_by!(slug: params[:slug])
    return if hide_unpublished_area(@area)

    @circuits = @area.main_circuits

    @popular_problems = @area.problems.shown.with_location.where(featured: true).order(grade: :desc, popularity: :desc)
    @group_siblings = @area.group_siblings
    @nearby_areas = @area.nearby_areas(except: @group_siblings)
  end

  # Printable topo sheet: every published photo with its lines drawn and numbered,
  # then the area's other problems
  def print
    @area = Area.find_by!(slug: params[:slug])
    return if hide_unpublished_area(@area)

    @topos, @numbers = number_topos(topo_lines(@area))

    @without_topo = without_topo(@area.problems.shown.with_location.includes(:circuit), @numbers)

    render layout: "print"
  end

  # Browse by boulder: each boulder with its photos (lines drawn and numbered) and problems
  BoulderSection = Struct.new(:boulder, :problems, :topos, :numbers, :without_topo, keyword_init: true)

  def boulders
    @area = Area.find_by!(slug: params[:slug])
    return if hide_unpublished_area(@area)

    # Problem.shown already leaves out problems on hidden boulders
    problems = @area.problems.shown.with_location.includes(:boulder, :circuit).to_a
    @problem_count = problems.size
    lines_by_boulder = topo_lines(@area).group_by { |line| line.problem.boulder_id }

    sections = problems.group_by(&:boulder_id).map do |boulder_id, boulder_problems|
      topos, numbers = number_topos(lines_by_boulder[boulder_id] || [])
      BoulderSection.new(boulder: boulder_problems.first.boulder, problems: boulder_problems,
                         topos: topos, numbers: numbers, without_topo: without_topo(boulder_problems, numbers))
    end

    # Named boulders A-Z, then unnamed ones; problems not on any boulder yet go last
    @loose, sections = sections.partition { |section| section.boulder.nil? }
    @loose = @loose.first
    @sections = sections.sort_by do |section|
      name = section.boulder.name
      [ name ? 0 : 1, I18n.transliterate(name.to_s).downcase, section.boulder.id ]
    end
  end
  def problems
    @area = Area.find_by!(slug: params[:slug])
    return if hide_unpublished_area(@area)

    # Hardest grade first; problems without a grade yet (nil) go last
    @problems = @area.problems.shown.with_location.order(popularity: :desc).
      group_by { |p| p.grade.presence }.sort_by { |grade, _| grade.to_s }.reverse
  end

  private

  # Lines on published photos for the area's public problems (shown, with a location: the
  # same problems the area page counts and the offline download saves)
  def topo_lines(area)
    Line.reorder(nil).joins(:topo).merge(Topo.published).
      where(problem_id: area.problems.shown.with_location.select(:id)).where.not(coordinates: nil).
      includes(:topo, problem: [ :circuit, :area ]).to_a
  end

  # Photos in boulder order (as linked automatically), lines left to right on each, and one
  # number per problem in reading order, reused if it's on more than one photo
  def number_topos(lines)
    topos = lines.group_by(&:topo).
      sort_by { |topo, _| [ topo.boulder_id || Float::INFINITY, topo.position || 0, topo.id ] }.
      map { |topo, topo_lines| [ topo, topo_lines.sort_by { |line| line.coordinates.first["x"].to_f } ] }

    numbers = {}
    topos.each { |_, topo_lines| topo_lines.each { |line| numbers[line.problem_id] ||= numbers.size + 1 } }
    [ topos, numbers ]
  end

  # Problems not on any of the numbered photos, easiest first
  def without_topo(problems, numbers)
    problems.reject { |problem| numbers.key?(problem.id) }.
      sort_by { |problem| [ Problem.grade_rank(problem.grade) || 99, problem.name_with_fallback.to_s ] }
  end

  # The crags list: each crag group in its place by name, with its crags under it, among
  # the crags that aren't in a group. [[area, nil], [cluster, [area, …]], …]
  def crag_list(areas)
    groups = areas.select(&:cluster_id).group_by(&:cluster)
    entries = areas.reject(&:cluster_id).map { |area| [ area, nil ] } + groups.to_a
    entries.sort_by { |item, _| I18n.transliterate(item.name).downcase }
  end
end
