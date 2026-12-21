class Admin::AreasController < Admin::BaseController
  before_action :require_super_admin, only: [ :new, :create, :destroy ]
  before_action :set_area,            only: [ :show, :edit, :update, :destroy ]
  before_action -> { require_area_access(@area.slug) }, only: [ :edit, :update ]

  def index
    sort = params[:sort] == "id" ? :id : :name
    @areas = if (slugs = current_admin_user.accessible_area_slugs)
      Area.where(slug: slugs).order(sort)
    else
      Area.order(sort)
    end
  end

  def new
    @area = Area.new(published: false, priority: 3)
  end

  def create
    @area = Area.new
    @area.assign_attributes(area_params)
    @area.tags = (@area.tags || []).compact_blank

    if @area.save
      flash[:notice] = "Area created"
      redirect_to edit_admin_area_path(@area)
    else
      flash.now[:error] = @area.errors.full_messages.join("; ")
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    set_area
  end

  def show
    set_area
    redirect_to admin_area_problems_path(@area, circuit_id: "first")
  end

  def update
    set_area

    @area.assign_attributes(area_params)
    @area.tags = (@area.tags || []).compact_blank

    if cover = params[:area][:cover]
      @area.cover = params[:area][:cover]
    end

    if @area.save
      flash[:notice] = "Area updated"
      redirect_to edit_admin_area_path(@area)
    else
      flash[:error] = @area.errors.full_messages.join("; ")
      render "edit", status: :unprocessable_entity
    end
  end

  def destroy
    set_area
    @area.destroy!
    flash[:notice] = "Area deleted"
    redirect_to admin_areas_path
  end

  private

  # Only super admins put a crag in a group: a group spans crags other area admins look after
  def area_params
    permitted = [ :name, :slug, :published, :priority, :short_name, :description_en, :warning_en, tags: [] ]
    permitted.unshift(:cluster_id) if current_admin_user.super_admin?
    params.require(:area).permit(*permitted)
  end

  def set_area
    @area = Area.find_by(slug: params[:slug] || params[:area_slug])
  end
end
