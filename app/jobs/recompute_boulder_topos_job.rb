class RecomputeBoulderToposJob < ApplicationJob
  queue_as :default

  # One edit can queue several of these at once (each saved boulder and problem queues its
  # own), and two running together on boulders that share a photo update the same topos in
  # opposite orders: PostgreSQL then kills one as a deadlock (seen 2026-12-14). Each run takes
  # a fraction of a second, so run them one at a time; the others wait their turn.
  limits_concurrency to: 1, key: "recompute_boulder_topos", duration: 5.minutes

  def perform(boulder_ids)
    Boulder.where(id: boulder_ids).order(:id).each(&:recompute_topos!)
  end
end
