# Guest articles: invite a writer, share their private link, switch it off. Super admins only:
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
