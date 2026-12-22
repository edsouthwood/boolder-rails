require "test_helper"
require "rake"

class SlugsTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("slugs:tidy")
    @area = Area.create!(name: "Bell Tor", slug: "belltor", published: true)
    @group = Cluster.create!(name: "Haytor Down", slug: "haytor-dowwm")
    @earlier = Area.create!(name: "Holwell Tor", slug: "holwell-tor", published: true)
    @account = AdminAccount.create!(username: "sam", password: "long enough password", role: "area_admin", area_slugs: %w[belltor])
  end

  teardown { ENV.delete("APPLY") }

  def run_task
    Rake::Task["slugs:tidy"].reenable
    capture_io { Rake::Task["slugs:tidy"].invoke }.first
  end

  test "a dry run lists the renames and changes nothing" do
    out = run_task

    assert_match "crag Bell Tor: belltor -> bell-tor", out
    assert_match "admin access moves for sam", out
    assert_match "Would rename 2", out
    assert_equal [ "belltor", "haytor-dowwm" ], [ @area.reload.slug, @group.reload.slug ]
    assert_equal %w[belltor], @account.reload.area_slugs
    assert_empty OldSlug.all
  end

  test "APPLY=1 renames, moves access and keeps old links; running it again changes nothing" do
    ENV["APPLY"] = "1"
    run_task

    assert_equal [ "bell-tor", "haytor-down" ], [ @area.reload.slug, @group.reload.slug ]
    assert_equal %w[bell-tor], @account.reload.area_slugs
    assert_equal @earlier, OldSlug.visible_record("HolwellTor")
    assert_equal "slugs:tidy", @area.audits.last.username

    assert_no_difference([ -> { OldSlug.count }, -> { Audited.audit_class.count } ]) { assert_match "Renamed 0", run_task }
  end

  test "a clash stops everything" do
    Area.create!(name: "Other", slug: "bell-tor")
    ENV["APPLY"] = "1"

    capture_io { assert_raises(SystemExit) { Rake::Task["slugs:tidy"].tap(&:reenable).invoke } }
    assert_equal "haytor-dowwm", @group.reload.slug
  end
end
