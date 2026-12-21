class MapController < ApplicationController
  include CountsPageViews
  count_page_views(:map, only: :index) { { area: @area } }

  layout "map"

  def index
    if params[:slug] && (area = Area.find_by(slug: params[:slug]))
      @area = area # FIXME: don't forget to refactor _map_nav when changing this
      # serialized_bounds falls back to the default Dartmoor view for an area with
      # nothing mapped yet, which otherwise has no bounds at all
      @bounds = map_bounds(area.serialized_bounds)
    elsif params[:slug] && (cluster = Cluster.visible.find_by(slug: params[:slug].to_s.downcase)) && (bounds = cluster.serialized_bounds)
      # A crag group spreads over a few km: let the map zoom out further than for one crag,
      # to the zoom its crags replace its point (map_layers.js GROUP_SPLIT_ZOOM)
      @cluster = cluster
      @bounds = map_bounds(bounds).merge(minZoom: 12)
    end

    if params[:pid] && (problem = Problem.find(params[:pid])) && !problem.hidden_from_public?
      location = if params[:contribute]
        problem.contribution_requests.first&.location_estimated
      else
        problem.location
      end

      return unless location.present?

      @problem = {
        id: problem.id, # FIXME: don't forget to refactor _map_nav when changing this
        lat: location.lat,
        lon: location.lon,
        name: problem.name_with_fallback,
        grade: problem.grade,
        path: helpers.problem_friendly_path(problem)
      }.
      with_indifferent_access.deep_transform_keys { |key| key.camelize(:lower) }
    end
  end

  private

  def map_bounds(bounds)
    {
      southWestLat: bounds[:south_west][:lat],
      southWestLon: bounds[:south_west][:lng],
      northEastLat: bounds[:north_east][:lat],
      northEastLon: bounds[:north_east][:lng]
    }.with_indifferent_access
  end
end
