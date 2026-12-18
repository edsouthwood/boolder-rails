# /healthcheck: deeper than Rails' /up (which only proves the app booted). Checks what has
# broken Bowda before without the site looking down: the database refusing writes (disk full,
# read-only after a crash), background jobs not running (no contribution emails), and the
# photo disk filling up. 200 when all pass, 503 otherwise; one "ok"/"FAIL" line per check,
# never error details, as anyone can read it. script/uptime_check.sh polls it.
class HealthchecksController < ActionController::Base
  # Photos are stored on the server's own disk (Active Storage :local)
  class_attribute :min_free_disk, default: 2.gigabytes
  # Solid Queue's supervisor and workers heartbeat every minute
  QUEUE_HEARTBEAT_WITHIN = 5.minutes

  def show
    results = checks.transform_values { |check| run(check) }
    body = results.map { |name, ok| "#{ok ? 'ok' : 'FAIL'} #{name}" }.join("\n") + "\n"
    render plain: body, status: results.values.all? ? :ok : :service_unavailable
  end

  private

  def checks
    {
      "database read" => -> { ActiveRecord::Base.connection.select_value("SELECT 1") == 1 },
      "database write" => -> { database_writes? },
      "background jobs" => -> { background_jobs_running? },
      "photo storage disk" => -> { free_disk_bytes(storage_root) >= min_free_disk }
    }
  end

  def run(check)
    check.call
  rescue StandardError => error
    Rails.logger.warn("Healthcheck failed: #{error.class}: #{error.message}")
    false
  end

  # A temporary table is private to this connection and gone when the transaction ends
  def database_writes?
    ActiveRecord::Base.transaction do
      connection = ActiveRecord::Base.connection
      connection.execute("CREATE TEMPORARY TABLE healthcheck_write (id integer) ON COMMIT DROP")
      connection.execute("INSERT INTO healthcheck_write VALUES (1)")
      connection.select_value("SELECT id FROM healthcheck_write") == 1
    end
  end

  # Only production runs Solid Queue (inside Puma); elsewhere there's nothing to check.
  def background_jobs_running?
    return true unless Rails.application.config.active_job.queue_adapter == :solid_queue

    SolidQueue::Process.where(last_heartbeat_at: QUEUE_HEARTBEAT_WITHIN.ago..).exists?
  end

  # The photo folder, or the app's own folder (same disk) before any photo has been stored
  def storage_root
    root = ActiveStorage::Blob.service.try(:root)
    root && File.directory?(root) ? root : Rails.root.to_s
  end

  # POSIX df: the second line's fourth column is the space available, in 1024-byte blocks
  def free_disk_bytes(path)
    output = IO.popen([ "df", "-Pk", path.to_s ], err: File::NULL, &:read)
    Integer(output.lines.fetch(1).split.fetch(3)) * 1024
  end
end
