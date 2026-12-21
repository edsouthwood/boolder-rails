# Sends every deliver_later email (see ApplicationMailer). Rails' own job gives up on the
# first error, so an email lost to a moment's trouble at the mail server was never sent
# (four in November 2026, "451 queue file write error"). These errors mean nothing went
# out, so trying again a few times over about ten minutes is safe.
class MailDeliveryJob < ActionMailer::MailDeliveryJob
  TEMPORARY_ERRORS = [
    Net::SMTPServerBusy, # 4xx replies: try again later
    Net::OpenTimeout, Net::ReadTimeout,
    Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH
  ].freeze

  retry_on(*TEMPORARY_ERRORS, wait: :polynomially_longer, attempts: 5)
end
