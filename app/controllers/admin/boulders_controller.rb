class Admin::BouldersController < Admin::BaseController
  before_action :set_area_from_slug, only: [ :index, :editor, :create, :placeholders, :listed ]
  before_action :set_boulder,        only: [ :update, :destroy, :visibility, :hull, :rename, :pin, :rock, :detach_name ]
  before_action -> { require_area_access((@area || @boulder.area).slug) }

  # Which boulders still need photos or lines (most urgent first)
  def index
    @progress = BoulderProgress.new(@area)
    @show_all = params[:show] == "all"
  end

  def editor
    @boulder_count = @area.boulders.placed.count
    # Names from a problem list that haven't been drawn yet
    @unplaced = @area.boulders.unplaced.where.not(name: nil).order(:name).
      left_joins(:problems).group(:id).select("boulders.*, count(problems.id) AS problems_count").
      map { |boulder| { id: boulder.id, name: boulder.name, problems: boulder.problems_count,
                        lat: boulder.location&.lat, lon: boulder.location&.lon }.compact }
    @focus_id = params[:boulder].to_i if params[:boulder].present?
    @place_id = params[:place].to_i if params[:place].present?
    @maptiler_key = Rails.application.credentials.dig(:maptiler, :api_key)
    @azure_maps_key = Rails.application.credentials.dig(:azure_maps, :subscription_key)
    @mapbox_key = ENV["MAPBOX_DEV_ACCESS_KEY"]
  end

  # Draws a new outline, or gives a listed (not yet drawn) boulder its outline
  def create
    boulder = params[:boulder_id].present? ? @area.boulders.unplaced.find(params[:boulder_id]) : @area.boulders.build
    boulder.polygon = build_polygon(params[:coordinates])
    boulder.save!
    render json: { id: boulder.id, name: boulder.name }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Placeholder outlines at every map pin of a listed boulder not drawn yet, to reshape later.
  # A pin already inside an outline is skipped: that outline probably is the boulder, so it
  # wants naming instead (or the pin is wrong).
  def placeholders
    made = []
    skipped = []
    Boulder.transaction do
      @area.boulders.unplaced.where.not(location: nil).order(:name).each do |boulder|
        if (outline = @area.boulders.placed.where("ST_DWithin(boulders.polygon, ?::geography, 0.5)", boulder.location.as_text).first)
          skipped << { id: boulder.id, name: boulder.display_name, inside: outline.display_name }
        else
          boulder.place_at_pin!
          made << { id: boulder.id, name: boulder.name, coordinates: boulder.polygon.exterior_ring.points.map { |p| [ p.x, p.y ] } }
        end
      end
    end
    render json: { made: made, skipped: skipped }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Sets the map pin of a boulder that isn't drawn yet. at: pasted text (a GPS position or a
  # grid reference, see CoordinatesText); lat + lon: a click, a drag or the phone's location;
  # all blank: removes the pin.
  def pin
    lat, lon = pin_position
    @boulder.pin_at!(lat, lon)
    render json: { ok: true, id: @boulder.id, lat: @boulder.location&.lat, lon: @boulder.location&.lon }.compact
  rescue CoordinatesText::Error, ArgumentError, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Adds a boulder name that isn't drawn yet, with a pin if a position is given
  def listed
    name = params[:name].to_s.squish
    raise ArgumentError, "Give the boulder a name" if name.empty?
    if (existing = @area.boulders.where("lower(name) = ?", name.downcase).first)
      raise ArgumentError, "#{existing.name} is already #{existing.placed? ? 'on the map' : 'on the list'}"
    end

    lat, lon = pin_position
    boulder = Boulder.transaction do
      @area.boulders.create!(name: name).tap { |created| created.pin_at!(lat, lon) if lat }
    end
    render json: { id: boulder.id, name: boulder.name, problems: 0, lat: boulder.location&.lat, lon: boulder.location&.lon }.compact
  rescue CoordinatesText::Error, ArgumentError, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Saves the outline and/or the name. Naming an outline after a listed boulder that isn't
  # drawn yet merges the two: the outline takes over that boulder's problems.
  def update
    absorbed = relisted = nil
    Boulder.transaction do
      @boulder.update!(polygon: untangled!(build_polygon(params[:coordinates]))) if params.key?(:coordinates)
      absorbed, relisted = apply_name(params[:name], params[:merge]) if params.key?(:name)
    end
    render json: { ok: true, name: @boulder.name, absorbed_id: absorbed&.id,
                   placeholder: (@boulder.placeholder if params.key?(:coordinates)),
                   relisted: relisted && listed_json(relisted) }.compact
  rescue NeedsChoice => e
    render json: e.details, status: :conflict
  rescue CrossesItself => e
    render json: { error: e.message, crossing: e.crossing }.compact, status: :unprocessable_entity
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Hide a whole boulder (outline and problems) from the public site, or bring it back.
  # JSON from the boulder editor; a form post from the Boulders list.
  def visibility
    @boulder.update!(hidden: ActiveModel::Type::Boolean.new.cast(params[:hidden]))
    respond_to do |format|
      format.json { render json: { ok: true, hidden: @boulder.hidden } }
      format.html do
        flash[:notice] = "#{@boulder.display_name} #{@boulder.hidden ? "hidden: it and its problems are off the public site" : "shown again"}"
        redirect_to url_from(params[:return_to]) || admin_area_boulders_path(area_slug: @boulder.area.slug)
      end
    end
  end

  # Leave an outlier boulder (and its problems) out of the crag's hull on the public map and
  # the box the map flies to (CragHulls, Area#bounds), or put it back in. From the Boulders list.
  def hull
    @boulder.update!(ignore_for_area_hull: ActiveModel::Type::Boolean.new.cast(params[:ignore]))
    flash[:notice] = "#{@boulder.display_name} #{@boulder.ignore_for_area_hull ? "left out of" : "back in"} the crag's outline on the map"
    redirect_to url_from(params[:return_to]) || admin_area_boulders_path(area_slug: @boulder.area.slug)
  end

  # Which other outlines are faces of the same rock (Boulder#set_rock!). Answers with the
  # area's rocks, since joining one can bring others along.
  def rock
    others = @boulder.area.boulders.find(Array(params[:with]))
    @boulder.set_rock!(others)
    render json: { ok: true, rocks: @boulder.area.boulders.where.not(rock_id: nil).pluck(:id, :rock_id).to_h }
  rescue ArgumentError, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Rename from the Boulders list: drawn outlines and listed names not on the map yet alike.
  # Its problems and photos stay with it. A name another boulder in the area already has is
  # refused: putting two boulders together is done in the boulder editor, which asks first.
  def rename
    name = params[:name].to_s.squish
    back = url_from(params[:return_to]) || admin_area_boulders_path(area_slug: @boulder.area.slug)
    old_name = @boulder.display_name

    if name.blank?
      flash[:alert] = "Give the boulder a name"
    elsif (namesake = @boulder.area.boulders.where.not(id: @boulder.id).where("lower(name) = ?", name.downcase).first)
      flash[:alert] = "#{namesake.display_name} is already a boulder at #{@boulder.area.name}. To put the two together, use the boulder editor."
    else
      @boulder.update!(name: name)
      flash[:notice] = old_name == name ? "Name unchanged" : "#{old_name} renamed #{name}"
    end
    redirect_to back
  end

  # Takes the name off an outline: the outline stays, unnamed, and the name goes back on the
  # list of names to draw with its problems, ready to give to another outline
  def detach_name
    relisted = Boulder.transaction { @boulder.relist! }
    render json: { ok: true, relisted: listed_json(relisted) }
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Deletes an outline. One with a name or problems has to say what happens to them:
  # keep "list" puts the name and problems back on the list to draw; "none" deletes the
  # name too and leaves the problems on no boulder.
  def destroy
    keep = params[:keep]
    problems = @boulder.problems.count
    if keep == "list"
      @boulder.remove_outline!
      return render json: { ok: true, relisted: listed_json(@boulder) }
    elsif keep != "none" && (@boulder.name.present? || problems.positive?)
      return render json: { needs_choice: true, name: @boulder.name, problems: problems,
                            error: "#{@boulder.display_name} wasn't deleted: say what to do with its name and problems (reload the page if you weren't asked)" }.compact, status: :conflict
    end

    @boulder.destroy!
    render json: { ok: true }
  rescue => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  # Renaming an outline that already has a listed name's problems to another listed name:
  # the admin has to say whether to swap names or merge both lots of problems
  class NeedsChoice < StandardError
    attr_reader :details
    def initialize(details) = (@details = details) && super("needs a choice")
  end

  # An edited outline whose edges cross (a "bow-tie"), with roughly where: [lng, lat]
  class CrossesItself < StandardError
    attr_reader :crossing
    def initialize(crossing) = (@crossing = crossing) && super("Outline crosses itself: move or remove a point to untangle it")
  end

  # Checked when an edited outline is saved, not when one is first drawn: LiDAR suggestions
  # can come out slightly tangled, and "Add all" shouldn't stop on them (tidy them after).
  def untangled!(polygon)
    sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, polygon.as_text ])
      SELECT (d).valid, ST_X((d).location), ST_Y((d).location)
      FROM (SELECT ST_IsValidDetail(ST_GeomFromText(?, 4326)) AS d) checked
    SQL
    valid, lng, lat = ActiveRecord::Base.connection.select_rows(sql).first
    return polygon if ActiveModel::Type::Boolean.new.cast(valid)

    raise CrossesItself.new(lng && [ lng.to_f, lat.to_f ])
  end

  # Returns [absorbed boulder, relisted boulder]; merge: nil (ask if it matters), "swap" or "merge"
  def apply_name(raw, merge = nil)
    name = raw.to_s.squish.presence
    namesake = name && @boulder.area.boulders.where.not(id: @boulder.id).where("lower(name) = ?", name.downcase).first
    unless namesake
      @boulder.update!(name: name)
      return
    end
    raise ArgumentError, "#{namesake.display_name} is already on the map with that name" if namesake.placed?

    relisted = nil
    if @boulder.name.present? && @boulder.problems.exists?
      case merge
      when "swap" then relisted = @boulder.relist!
      when "merge" then nil
      else raise NeedsChoice.new(needs_choice: true, current: @boulder.name, current_problems: @boulder.problems.count,
                                 target: namesake.name, target_problems: namesake.problems.count)
      end
    end
    @boulder.absorb!(namesake)
    [ namesake, relisted ]
  end

  # A listed boulder as the editor's "Not on the map yet" list wants it
  def listed_json(boulder)
    { id: boulder.id, name: boulder.name, problems: boulder.problems.count,
      lat: boulder.location&.lat, lon: boulder.location&.lon }.compact
  end

  # [lat, lon] from the at text or lat/lon numbers; [nil, nil] when none are given
  def pin_position
    return CoordinatesText.parse(params[:at]) if params[:at].present?
    return [ nil, nil ] if params[:lat].blank? && params[:lon].blank?

    lat = Float(params[:lat].to_s, exception: false)
    lon = Float(params[:lon].to_s, exception: false)
    raise ArgumentError, "Latitude and longitude must be numbers" if lat.nil? || lon.nil? || lat.abs > 90 || lon.abs > 180
    [ lat, lon ]
  end

  def set_area_from_slug
    @area = Area.find_by!(slug: params[:area_slug])
  end

  def set_boulder
    @boulder = Boulder.find(params[:id])
  end

  def build_polygon(coordinates)
    pts = Array(coordinates).map { |c| FACTORY.point(c[0].to_f, c[1].to_f) }
    raise ArgumentError, "At least 3 points required" if pts.size < 3
    pts << pts.first unless pts.last.x == pts.first.x && pts.last.y == pts.first.y
    FACTORY.polygon(FACTORY.linear_ring(pts))
  end
end
