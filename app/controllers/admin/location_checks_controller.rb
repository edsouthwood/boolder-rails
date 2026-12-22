# The Locations tab of an area: problems and boulders whose position looks obviously wrong
# (LocationCheck). Read-only; each row links to where the position is fixed.
class Admin::LocationChecksController < Admin::BaseController
  before_action :set_area_and_check_access

  def show
    @suspects = LocationCheck.for_area(@area)
  end

  private

  def set_area_and_check_access
    @area = Area.find_by!(slug: params[:area_slug])
    require_area_access(@area.slug)
  end
end
