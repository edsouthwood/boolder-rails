# The problems on a guest's list, changed one at a time by article_editor_controller.js
class Writing::EntriesController < Writing::BaseController
  rate_limit to: 400, within: 10.minutes,
             with: -> { render json: { error: "Too many saves. Wait a few minutes, then try again." }, status: :too_many_requests }
  before_action :require_editable
  before_action :set_entry, except: :create

  def create
    entry = @article.entries.new(problem_id: params[:problem_id])
    return render_errors(entry) unless entry.save

    render json: { html: render_to_string(partial: "writing/entries/entry", formats: :html, locals: { entry: entry }) }, status: :created
  end

  def update
    if params[:remove_photo].present?
      @entry.photo.purge_later
      return render json: { photo_url: nil }
    end

    attributes = params.fetch(:article_entry, {}).permit(*ArticleEntry::LIMITS.keys)
    attributes[:photo] = params[:photo] if params[:photo].respond_to?(:content_type)
    return render_errors(@entry) unless @entry.update(attributes)

    render json: { photo_url: (helpers.cdn_image_url(@entry.photo.variant(:large)) if attributes.key?(:photo)) }
  end

  def move
    render json: { moved: @entry.move!(params[:direction]) }
  end

  def destroy
    @entry.destroy!
    render json: {}
  end

  private

  def set_entry
    @entry = @article.entries.find_by(id: params[:id])
    render json: { error: "That problem is no longer on your list. Reload the page." }, status: :not_found unless @entry
  end
end
