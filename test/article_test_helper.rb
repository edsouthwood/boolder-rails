# Builds guest articles for tests
module ArticleTestHelper
  def make_area(name = "Test Tor", published: true)
    Area.create!(name: name, slug: "#{name.parameterize}-#{SecureRandom.hex(3)}", published: published)
  end

  def make_problem(name, area: (@article_area ||= make_area), **attributes)
    Problem.create!(name: name, area: area, grade: "6a", steepness: "wall", location: FACTORY.point(-3.8, 50.6), **attributes)
  end

  def make_article(problems: 3, **attributes)
    article = Article.create!(writer_name: "Ann", title: "Best sandbags", summary: "Harder than they look.", intro: "I fell off them all.", **attributes)
    problems.times { |i| article.entries.create!(problem: make_problem("Sandbag #{i + 1}"), reason: "Reason #{i + 1}") }
    article.reload
  end

  # A real JPEG holding EXIF (a camera make), to check it's gone from what's shown
  def jpeg_with_exif
    require "vips"
    path = Rails.root.join("tmp", "exif-#{SecureRandom.hex(4)}.jpg").to_s
    image = Vips::Image.black(80, 60, bands: 3).copy(interpretation: :srgb)
    image = image.mutate { |m| m.set_type!(GObject::GSTR_TYPE, "exif-ifd0-Make", "SecretCam") }
    image.jpegsave(path)
    @exif_files = (@exif_files || []) << path
    path
  end

  def delete_exif_files
    File.delete(*@exif_files) if @exif_files
  end
end
