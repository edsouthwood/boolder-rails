require "test_helper"
require "rake"

class EstimateLocationsTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("problems:estimate_locations")
    @area = Area.create!(name: "Bonehill", slug: "bonehill")
    # Made before the boulder had a pin, as a problem-list import does, then pinned without callbacks
    @boulder = @area.boulders.create!(name: "Pinned")
    @problem = @area.problems.create!(name: "Listed", steepness: "wall", boulder: @boulder)
    @nowhere = @area.problems.create!(name: "No boulder", steepness: "wall")
    @boulder.update_columns(location: FACTORY.point(-3.9, 50.6))
  end

  teardown do
    Rake::Task["problems:estimate_locations"].reenable
    ENV.delete("APPLY")
  end

  test "a dry run lists boulder estimates without saving them" do
    out, = capture_io { Rake::Task["problems:estimate_locations"].invoke }

    assert_match(/would place bonehill ##{@problem.id} Listed from boulder ##{@boulder.id} Pinned \(pin\)/, out)
    assert_nil @problem.reload.location
  end

  test "APPLY=1 places problems from their boulder's pin, flagged as estimates and audited" do
    ENV["APPLY"] = "1"
    capture_io { Rake::Task["problems:estimate_locations"].invoke }

    assert @problem.reload.location_estimated?
    assert_in_delta 50.6, @problem.lat, 0.0001
    assert_equal "problems:estimate_locations", @problem.audits.last.username
    assert_nil @nowhere.reload.location
  end
end
