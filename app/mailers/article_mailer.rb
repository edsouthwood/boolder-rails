# Emails about guest articles: staff when one is sent in, the writer when it's sent back or
# published. The private link goes to nobody but the writer.
class ArticleMailer < ApplicationMailer
  before_action { @article = params[:article] }

  def submitted_email
    mail(to: ContributeMailer.notification_recipients, subject: "Article to review: #{@article.display_title}")
  end

  def sent_back_email
    return if @article.writer_email.blank?

    mail(to: @article.writer_email, subject: "Your bowda article: a few changes")
  end

  def published_email
    return if @article.writer_email.blank?

    mail(to: @article.writer_email, subject: "Your bowda article is on the site")
  end
end
