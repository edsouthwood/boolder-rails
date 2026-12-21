# A crag group's public page (/dartmoor/bovey-woods): its published crags side by side,
# each with its own parking, to help pick one for the day
class ClustersController < ApplicationController
  def show
    @cluster = Cluster.find_by!(slug: params[:slug].to_s.downcase)
    @areas = @cluster.published_areas
    render_404 if @areas.empty?
  end
end
