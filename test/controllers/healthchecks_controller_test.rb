require "test_helper"

class HealthchecksControllerTest < ActionDispatch::IntegrationTest
  teardown { HealthchecksController.min_free_disk = 2.gigabytes }

  test "passes with one line per check" do
    get healthcheck_path
    assert_response :ok
    assert_equal [ "ok database read", "ok database write", "ok background jobs", "ok photo storage disk" ], response.body.lines.map(&:chomp)
  end

  test "a failing check makes it 503 without saying why" do
    HealthchecksController.min_free_disk = 10**18 # more than any disk has
    get healthcheck_path
    assert_response :service_unavailable
    assert_includes response.body, "FAIL photo storage disk"
    assert_includes response.body, "ok database write"
  end

  test "background jobs fail when no Solid Queue process has checked in recently" do
    controller = HealthchecksController.new
    Rails.application.config.active_job.stub(:queue_adapter, :solid_queue) do
      SolidQueue::Process.stub(:where, ->(*) { Struct.new(:exists?).new(false) }) do
        assert_not controller.send(:background_jobs_running?)
      end
    end
  end
end
