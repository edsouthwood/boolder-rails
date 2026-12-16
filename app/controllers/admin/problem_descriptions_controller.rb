# Problem descriptions from a spreadsheet: download the area's problems as a CSV, fill in
# descriptions, upload it, check the preview, apply. See ProblemDescriptionsCsv.
class Admin::ProblemDescriptionsController < Admin::BaseController
  before_action :set_area_and_check_access

  def new
    respond_to do |format|
      format.html
      format.csv do
        send_data ProblemDescriptionsCsv.export(@area), filename: ProblemDescriptionsCsv.filename(@area),
          type: "text/csv; charset=utf-8"
      end
    end
  end

  def preview
    file = params[:file]
    return redirect_to(start_path, flash: { error: "Choose the CSV file first." }) unless file.respond_to?(:read)

    @text = ProblemDescriptionsCsv.read_text(file.read(ProblemDescriptionsCsv::MAX_BYTES + 1).to_s)
    @import = ProblemDescriptionsCsv.new(@area, @text)
  rescue ProblemDescriptionsCsv::Error => e
    redirect_to start_path, flash: { error: e.message }
  end

  def create
    import = ProblemDescriptionsCsv.new(@area, params[:text].to_s.first(ProblemDescriptionsCsv::MAX_BYTES))
    count = import.apply!(only: Array(params[:apply]))
    redirect_to admin_area_problems_path(area_slug: @area.slug),
      notice: count.zero? ? "No descriptions changed." : "#{count} #{count == 1 ? "description" : "descriptions"} saved."
  rescue ProblemDescriptionsCsv::Error, ActiveRecord::RecordInvalid => e
    message = e.respond_to?(:record) ? "#{e.record.name_with_fallback} (##{e.record.id}): #{e.record.errors.full_messages.to_sentence}" : e.message
    redirect_to start_path, flash: { error: "Nothing was saved: #{message}" }
  end

  private

  def set_area_and_check_access
    @area = Area.find_by!(slug: params[:area_slug])
    require_area_access(@area.slug)
  end

  def start_path
    admin_area_problem_descriptions_path(area_slug: @area.slug)
  end
end
