# Guest articles: invite a writer, share their private link, review what they send and publish it. Super admins only:
# an article can list problems from any crag.
class Admin::ArticlesController < Admin::BaseController
  before_action :require_super_admin
  before_action :set_article, except: [ :index, :new, :create ]

  def index
    @articles = Article.order(updated_at: :desc).page(params[:page]).per(50)
    @entry_counts = ArticleEntry.where(article_id: @articles.map(&:id)).group(:article_id).count
  end

  def new
    @article = Article.new
  end

  def create
    @article = Article.new(params.require(:article).permit(:writer_name, :title, :writer_email))
    if @article.save
      redirect_to admin_article_path(@article), flash: { notice: "Invite ready. Copy the link below and send it to #{ERB::Util.html_escape(@article.writer_name)}." }
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def publish
    if @article.publish!(reviewed_by: current_admin_user.username)
      ArticleMailer.with(article: @article).published_email.deliver_later
      redirect_to admin_article_path(@article), flash: { notice: "Published. #{helpers.link_to("See it on the site", article_path(@article.slug), class: "underline")}" }
    else
      redirect_to admin_article_path(@article), flash: { error: "Not published: it has to be sent in, with nothing left to do." }
    end
  end

  def send_back
    note = params[:moderator_note].to_s.strip
    return redirect_to(admin_article_path(@article), flash: { error: "Write a note saying what to change." }) if note.blank?

    if @article.send_back!(reviewed_by: current_admin_user.username, note: note)
      ArticleMailer.with(article: @article).sent_back_email.deliver_later
      redirect_to admin_article_path(@article), flash: { notice: @article.writer_email ? "Sent back, and emailed to them." : "Sent back. We have no email address for them, so tell them yourself." }
    else
      redirect_to admin_article_path(@article), flash: { error: "It isn't waiting for review." }
    end
  end

  def unpublish
    @article.unpublish!(reviewed_by: current_admin_user.username)
    redirect_to admin_article_path(@article), flash: { notice: "Taken off the site. It's a draft again, so the writer's link can change it: switch the link off if you don't want that." }
  end

  def switch_link
    @article.update!(link_disabled_at: @article.link_enabled? ? Time.current : nil)
    redirect_to admin_article_path(@article), flash: { notice: @article.link_enabled? ? "Link switched on." : "Link switched off. It stopped working straight away." }
  end

  def replace_link
    @article.replace_link!
    redirect_to admin_article_path(@article), flash: { notice: "New link made. The old one no longer works, so send this one." }
  end

  def destroy
    return redirect_to(admin_article_path(@article), flash: { error: "Unpublish it before deleting it." }) if @article.published?

    @article.destroy!
    redirect_to admin_articles_path, flash: { notice: "Article deleted." }
  end

  private

  def set_article
    @article = Article.find(params[:id])
  end
end
