class ReportsController < ApplicationController
  include RemembersContributor

  invisible_captcha only: [ :create ], on_spam: :handle_spam, on_timestamp_spam: :handle_timestamp_spam

  def new
    @contribution = Contribution.new(**remembered_contributor, problem: Problem.find_by(id: params[:problem_id]))
  end

  # HTML for a plain form post; JSON for report_form_controller.js / offline_reports.js,
  # which send (or later replay) the form via fetch and need to know whether it worked.
  def create
    # A retry of a report already saved (its first reply was lost): say it worked, once.
    return render_saved if repeated_report?

    @contribution = Contribution.new(contribution_params)
    @contribution.problem = Problem.find_by(id: params.dig(:contribution, :problem_id))

    remember_contributor(@contribution)

    if save_once
      ContributeMailer.with(contribution: @contribution).new_contribution_email.deliver_later
      render_saved
    elsif @duplicate
      render_saved
    else
      respond_to do |format|
        format.html { render "new", status: :unprocessable_entity }
        format.json { render json: { errors: @contribution.errors.full_messages }, status: :unprocessable_entity }
      end
    end
  end

  private

  def client_key
    params.dig(:contribution, :client_key).presence
  end

  def repeated_report?
    client_key && Contribution.exists?(client_key: client_key)
  end

  # Two copies of one report can arrive together; the unique index lets only one in.
  def save_once
    @contribution.save
  rescue ActiveRecord::RecordNotUnique
    @duplicate = true
    false
  end

  def render_saved
    flash[:notice] = t("views.reports.new.flash_success")
    respond_to do |format|
      format.html { redirect_to contribute_path }
      format.json { render json: { ok: true }, status: :created }
    end
  end

  # invisible_captcha honeypot tripped — silently drop and send the bot home.
  def handle_spam
    respond_to do |format|
      format.html { redirect_to contribute_path }
      format.json { render json: { errors: [ "rejected" ] }, status: :unprocessable_entity }
    end
  end

  # Submitted too soon after the form was loaded (or without loading it at all).
  # HTML keeps invisible_captcha's default behaviour.
  def handle_timestamp_spam
    respond_to do |format|
      format.html do
        flash[:error] = InvisibleCaptcha.timestamp_error_message
        redirect_back(fallback_location: root_path)
      end
      format.json { render json: { errors: [ "too_fast" ] }, status: :unprocessable_entity }
    end
  end

  def contribution_params
    params.require(:contribution).permit(
      :comment, :contributor_name, :contributor_email, :client_key
    )
  end
end
