class ApplicationJob < ActiveJob::Base
  # A deadlock rolls the whole job back, so running it again is safe
  retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 5

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
