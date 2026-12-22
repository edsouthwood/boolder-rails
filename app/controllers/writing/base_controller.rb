# A guest writing an article through their private link (/write/<token>). There's no login:
# the token is looked up on every request, so switching a link off works at once. A super
# admin who is signed in can use the same pages to edit an article in any state.
class Writing::BaseController < ApplicationController
  before_action :set_article
  before_action :keep_private

  helper_method :editable?, :editing_as_admin?

  private

  def set_article
    @article = Article.find_by(token: params[:token].to_s)
    return render_404 unless @article
    return if @article.link_enabled? || editing_as_admin?

    respond_to do |format|
      format.json { render json: { error: "This link has been switched off." }, status: :forbidden }
      format.any { render "writing/articles/link_off", formats: :html, status: :forbidden }
    end
  end

  # The address is the key, so nothing should store it or pass it on. (same-origin, not
  # no-referrer: that makes browsers send "Origin: null" with forms, which Rails refuses.)
  def keep_private
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "same-origin"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
  end

  def editable? = @article.draft? || editing_as_admin?

  def editing_as_admin?
    return @editing_as_admin if defined?(@editing_as_admin)

    @editing_as_admin = admin_session? && AdminAccount.enabled.super_admins.exists?(id: session[:admin_account_id])
  end

  def require_editable
    return if editable?

    render json: { error: "This article has been sent in, so it can't be changed now." }, status: :conflict
  end

  def render_errors(record)
    render json: { error: record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end

  # Used by audited: who changed the state
  def authenticated_user
    editing_as_admin? ? session[:admin_user_name] : "guest writer"
  end
end
