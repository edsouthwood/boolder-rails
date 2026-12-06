namespace :problems do
  desc "Give unlocated problems an estimated location from their photo, else from their boulder's outline or map pin. Dry run unless APPLY=1; AREA=slug limits it to one area; AUDIT_AS=name for the audit log"
  task estimate_locations: :environment do
    apply = ENV["APPLY"] == "1"
    located_boulders = Boulder.where("boulders.polygon IS NOT NULL OR boulders.location IS NOT NULL")
    problems = Problem.without_location.
      where(id: Line.select(:problem_id)).or(Problem.without_location.where(boulder_id: located_boulders.select(:id))).
      includes(:area, :boulder, lines: :topo).order(:area_id, :boulder_id, :id)
    problems = problems.where(area: Area.find_by!(slug: ENV["AREA"])) if ENV["AREA"].present?

    located = 0
    cursors = Hash.new { |h, k| h[k] = {} } # one spread per boulder, so a batch doesn't search taken spots again
    problems.each do |problem|
      topos = problem.lines.sort_by { |l| [ l.coordinates ? 0 : 1, l.id ] }.filter_map(&:topo).uniq
      topo, point = topos.lazy.filter_map { |t| (p = t.estimated_location_for(problem)) && [ t, p ] }.first
      boulder = problem.boulder
      # A dry run saves nothing, so its boulder spots can land on each other: approximate
      point = boulder.estimated_location_for(problem, cursor: apply ? cursors[boulder.id] : nil) if point.nil? && boulder
      label = "#{problem.area&.slug} ##{problem.id} #{problem.name_with_fallback}"

      if point.nil?
        puts "  skip  #{label}: no photo GPS, placed problem on its photo, or boulder outline or pin to go on"
        next
      end

      if apply
        saved = Audited.audit_class.as_user(ENV.fetch("AUDIT_AS", "problems:estimate_locations")) do
          topo ? topo.estimate_location!(problem) : problem.update(location: point, location_estimated: true)
        end
        next puts("  FAILED #{label}: #{problem.errors.full_messages.to_sentence}") unless saved
      end
      located += 1
      source = topo ? "topo ##{topo.id}" : "boulder ##{boulder.id} #{boulder.display_name} (#{boulder.placed? ? "outline" : "pin"})"
      puts "  #{apply ? "placed" : "would place"} #{label} from #{source} at #{point.lat.round(6)}, #{point.lon.round(6)}"
    end

    puts "#{apply ? "Placed" : "Would place"} #{located} of #{problems.size} problems (marked estimated).#{" Run with APPLY=1 to save. Spots are approximate in a dry run." unless apply}"
  end
end
