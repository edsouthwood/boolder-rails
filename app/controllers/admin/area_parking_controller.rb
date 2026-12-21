# The Parking tab of an area: where to park for this crag, how far it is to walk, and an
# optional suggested approach path (drawn, or uploaded as GPX: approach_editor_controller.js).
# Area admins manage their own crags' parking. A parking spot (Poi) can serve several crags;
# only someone who looks after all of them may rename or move it (Poi#editable_by?).
class Admin::AreaParkingController < Admin::BaseController
  before_action :set_area_and_check_access
  before_action :set_route, only: [ :edit, :update, :destroy ]

  def index
    @routes = @area.poi_routes.includes(:poi).order(:distance)
  end

  def new
    @route = @area.poi_routes.new(transport: "walking")
    @poi = Poi.new(poi_type: "parking")
    @nearby = nearby_parking
  end

  def create
    @poi = params[:poi_id].present? ? Poi.find(params[:poi_id]) : Poi.new(poi_params.merge(poi_type: "parking"))
    @route = @area.poi_routes.new(route_params.merge(poi: @poi))

    PoiRoute.transaction do
      @poi.save! if @poi.new_record?
      @route.save!
    end
    redirect_to admin_area_parking_path(area_slug: @area.slug), notice: "Parking added"
  rescue ActiveRecord::RecordInvalid => e
    @poi = Poi.new(poi_params) unless @poi.new_record? # the fields are for a new spot
    @nearby = nearby_parking
    flash.now[:error] = e.record.errors.full_messages.to_sentence
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    PoiRoute.transaction do
      @route.update!(route_params)
      @poi.update!(poi_params) if @poi.editable_by?(current_admin_user) && params[:poi].present?
    end
    redirect_to admin_area_parking_path(area_slug: @area.slug), notice: "Parking updated"
  rescue ActiveRecord::RecordInvalid => e
    flash.now[:error] = e.record.errors.full_messages.to_sentence
    render :edit, status: :unprocessable_entity
  end

  # Takes the parking off this crag; the spot itself stays for any other crag using it
  def destroy
    @route.destroy!
    redirect_to admin_area_parking_path(area_slug: @area.slug), notice: "#{@poi.name} is no longer listed for #{@area.name}"
  end

  private

  def set_area_and_check_access
    @area = Area.find_by!(slug: params[:area_slug])
    require_area_access(@area.slug)
  end

  def set_route
    @route = @area.poi_routes.find(params[:id])
    @poi = @route.poi
  end

  def nearby_parking
    Poi.parking.near_area(@area).where.not(id: @area.poi_routes.select(:poi_id)).limit(20)
  end

  def route_params
    params.require(:poi_route).permit(:distance, :transport, :path_json)
  end

  def poi_params
    params.fetch(:poi, {}).permit(:name, :short_name, :google_url, :location_lat, :location_lon)
  end
end
