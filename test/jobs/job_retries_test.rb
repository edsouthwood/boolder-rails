require "test_helper"
require "minitest/mock"

# Jobs that failed for a passing reason are tried again instead of sitting in failed jobs
class JobRetriesTest < ActiveJob::TestCase
  test "boulder photo re-links run one at a time" do
    assert_equal 1, RecomputeBoulderToposJob.concurrency_limit
    assert_equal "recompute_boulder_topos", RecomputeBoulderToposJob.new([ 1 ]).concurrency_key.split("/").last
  end

  test "a job that hits a deadlock is queued again" do
    Boulder.stub(:where, ->(*) { raise ActiveRecord::Deadlocked, "deadlock detected" }) do
      RecomputeBoulderToposJob.perform_now([ 25, 26 ])
    end

    assert_enqueued_jobs 1, only: RecomputeBoulderToposJob
  end

  test "every mailer sends through the retrying delivery job" do
    [ ContributeMailer, PhotoContributionMailer, CragSuggestionMailer, TestMailer ].each do |mailer|
      assert_equal MailDeliveryJob, mailer.delivery_job, mailer.name
    end
  end

  test "an email the mail server turns away for now is tried again" do
    TestMailer.stub(:test_email, -> { raise Net::SMTPServerBusy, "451 4.3.0 Error: queue file write error" }) do
      MailDeliveryJob.perform_now("TestMailer", "test_email", "deliver_now", args: [])
    end

    assert_enqueued_jobs 1, only: MailDeliveryJob
  end
end
