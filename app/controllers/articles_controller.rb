# The beginner's guide and other fixed pages, and guests' list articles (index and show)
class ArticlesController < ApplicationController
  include CountsPageViews
  count_page_views :article, only: :show

  def index
    @articles = Article.published.with_attached_cover.order(published_at: :desc)
    # Nothing to list yet. A temporary redirect: browsers remember a permanent one.
    redirect_to beginners_guide_path if @articles.empty?
  end

  def show
    @article = Article.published.find_by!(slug: params[:slug].to_s)
  end

  def choose_area
    # see https://guides.rubyonrails.org/caching_with_rails.html#avoid-caching-instances-of-active-record-objects
    @beginner_areas_ids = Rails.cache.fetch("articles/choose_area/beginner_friendly_areas_ids", expires_in: 12.hours) do
      Area.beginner_friendly.pluck(:id)
    end
  end

  def top_areas_train
    @train_stations = Poi.train_station.all
  end

  def top_areas_dry_fast
    # see https://guides.rubyonrails.org/caching_with_rails.html#avoid-caching-instances-of-active-record-objects
    @areas_ids = Area.published.any_tags(:dry_fast).pluck(:id).shuffle
  end

  def top_areas_sheltered
    @areas_ids = Area.published.any_tags(:sheltered).pluck(:id).shuffle
  end
end
