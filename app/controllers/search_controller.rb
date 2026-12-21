class SearchController < ApplicationController
  def search
    query = params[:query]
    # Only signed-in admins may see unpublished problems.
    show_unpublished = params[:show_unpublished].present? && admin_session?

    area_results = perform_area_search(query)
    group_results = perform_group_search(query)

    problem_results = perform_problem_search(query, show_unpublished)

    render json: format_group_results(group_results) + format_results(area_results, problem_results)
  end

  private

  def perform_area_search(query)
    tsearch_results = Area.published.tsearch_search(query).includes(:boulders).limit(10).to_a
    return tsearch_results if tsearch_results.present?

    trigram_low_results = Area.published.trigram_search_low_threshold(query).includes(:boulders).limit(3).to_a
    trigram_low_results
  end

  # Crag groups (Bovey Woods) with a published crag, by name: there are only a few
  def perform_group_search(query)
    return [] if query.blank?

    Cluster.visible.where("name ILIKE ?", "%#{Cluster.sanitize_sql_like(query.strip)}%").order(:name).limit(3).to_a
  end

  # Shaped like an area result, so the map flies to the group and other pages open it
  def format_group_results(groups)
    groups.filter_map do |group|
      bounds = group.serialized_bounds or next
      { id: "group-#{group.id}", name: group.name, bounds: bounds, path: cluster_path(group), type: "Area", kind: "group", min_zoom: 12 }
    end
  end

  def perform_problem_search(query, show_unpublished)
    tsearch_results = Problem.tsearch_search(query).with_unpublished(show_unpublished).includes(:area, :circuit).limit(10).to_a
    return tsearch_results if tsearch_results.present?

    trigram_low_results = Problem.trigram_search_low_threshold(query).with_unpublished(show_unpublished).includes(:area, :circuit).limit(9).to_a
    trigram_low_results
  end

  def format_results(area_results, problem_results)
    formatted_results = area_results.map do |area|
      {
        id: area.id,
        name: area.name,
        bounds: area.serialized_bounds,
        # Canonical page URL, so a result opens directly (no /redirects hop) — which
        # also works offline when the page is saved.
        path: area_path(area),
        type: "Area"
      }
    end

    formatted_results += problem_results.map do |problem|
      {
        id: problem.id,
        name: problem.name,
        area_name: problem.area.name,
        published: problem.published?,
        circuit_number: problem.circuit_number_simplified,
        circuit_color: problem.circuit&.color,
        geolocation: problem.geolocation,
        grade: problem.grade,
        path: helpers.problem_friendly_path(problem),
        type: "Problem"
      }
    end

    formatted_results
  end
end
