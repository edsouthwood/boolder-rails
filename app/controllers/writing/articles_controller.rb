class Writing::ArticlesController < Writing::BaseController
  # Each box saves itself as it's typed in, so this is generous for a writer and a cap on anyone else
  rate_limit to: 400, within: 10.minutes, only: :update,
             with: -> { render json: { error: "Too many saves. Wait a few minutes, then try again." }, status: :too_many_requests }
  before_action :require_editable, only: :update

  def show
    render :sent unless editable?
  end

  # One box, or the cover photo, at a time
  def update
    if params[:remove_photo].present?
      @article.cover.purge_later
      return render json: { photo_url: nil }
    end

    attributes = params.fetch(:article, {}).permit(*Article::WRITER_FIELDS)
    attributes[:cover] = params[:photo] if params[:photo].respond_to?(:content_type)
    return render_errors(@article) unless @article.update(attributes)

    render json: { photo_url: (helpers.cdn_image_url(@article.cover.variant(:large)) if attributes.key?(:cover)) }
  end

  def preview
  end

  def submit
    if params[:rights].blank?
      redirect_to writing_path(@article.token), flash: { error: "Tick the box about your words and photos before you send it." }
    elsif @article.submit!
      ArticleMailer.with(article: @article).submitted_email.deliver_later
      redirect_to writing_path(@article.token), flash: { notice: "Sent. Thank you!" }
    elsif @article.draft?
      redirect_to writing_path(@article.token, anchor: "send"), flash: { error: "Not quite ready: see the list above the Send button." }
    else
      redirect_to writing_path(@article.token)
    end
  end
end
