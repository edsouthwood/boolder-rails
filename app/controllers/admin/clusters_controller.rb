# Crag groups (Bovey Woods…): several crags shown together on one public page.
# Super admins only, since a group spans crags that different area admins may look after.
class Admin::ClustersController < Admin::BaseController
  before_action :require_super_admin
  before_action :set_cluster, only: [ :edit, :update, :destroy ]

  def index
    @clusters = Cluster.includes(:areas).order(:name)
  end

  def new
    @cluster = Cluster.new
  end

  def create
    @cluster = Cluster.new(cluster_params)
    save_and_redirect("Crag group created", :new)
  end

  def edit
  end

  def update
    @cluster.assign_attributes(cluster_params)
    save_and_redirect("Crag group updated", :edit)
  end

  def destroy
    @cluster.destroy!
    flash[:notice] = "Crag group deleted; its crags are still there"
    redirect_to admin_clusters_path
  end

  private

  def save_and_redirect(notice, failure_view)
    saved = Cluster.transaction do
      raise ActiveRecord::Rollback unless @cluster.save

      assign_areas
      true
    rescue ActiveRecord::RecordInvalid => e
      @cluster.errors.add(:base, "#{e.record.name}: #{e.record.errors.full_messages.to_sentence}")
      raise ActiveRecord::Rollback
    end

    if saved
      flash[:notice] = notice
      redirect_to admin_clusters_path
    else
      flash.now[:error] = @cluster.errors.full_messages.join("; ")
      render failure_view, status: :unprocessable_entity
    end
  end

  # The ticked crags join the group (leaving any other); unticked ones leave it
  def assign_areas
    ids = Array(params.dig(:cluster, :area_ids)).compact_blank.map(&:to_i)
    @cluster.areas.where.not(id: ids).find_each { |area| area.update!(cluster: nil) }
    Area.where(id: ids).where("cluster_id IS DISTINCT FROM ?", @cluster.id).find_each { |area| area.update!(cluster: @cluster) }
  end

  def cluster_params
    params.require(:cluster).permit(:name, :slug, :description)
  end

  def set_cluster
    @cluster = Cluster.find_by!(slug: params[:slug])
  end
end
