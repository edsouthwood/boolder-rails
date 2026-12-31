source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby "3.4.13"

gem "rails", "~> 8.1.0"
gem "puma", "~> 8.0.3"
gem "pg"
gem "pg_search"
gem "activerecord-postgis-adapter", "~> 11.1"
gem "aws-sdk-s3"
gem "image_processing", "~> 2.0", ">= 2.0.3"
gem "ruby-vips", require: false # image_processing 2 no longer pulls it in; loaded by config/initializers/vips.rb
gem "propshaft"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "tailwindcss-rails", "~> 3.3.1" # pin to tailwindcss 3.3.1 (weird bug with 4.0 on my machine: https://github.com/tailwindlabs/tailwindcss/issues/17728#issuecomment-2884340873)
gem "bcrypt", "~> 3.1.7"
gem "tzinfo-data", platforms: %i[ windows jruby ]
gem "solid_cache"
gem "solid_cable"
gem "solid_queue"
gem "mission_control-jobs"

gem "bootsnap", require: false
gem "kamal", require: false
gem "thruster", require: false

gem "bugsnag"

# Leaving Ruby's default gems: csv went in 3.4 (the bulk upload, imports and
# open-data export use it directly); benchmark goes in 4.0 (mini_magick loads it).
gem "csv"
gem "benchmark"
# Ruby 3.4 bundles psych 5.2.2, which has security holes the gem scan can't see
# unless psych is listed here. Drop this once Ruby bundles 5.5.4 or later.
gem "psych", ">= 5.5.4"
gem "kaminari"
gem "httparty"
gem "colorize"
gem "audited"
gem "ostruct" # TODO: remove
gem "rgeo-geojson", "~> 2.1.1" # TODO: update
gem "differ"
gem "breadcrumbs_on_rails"
gem "meta-tags"
gem "rack-attack"
gem "json", "~> 3.1"
gem "invisible_captcha"

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "rubocop-rails-omakase", require: false
  gem "pry"
  gem "dotenv-rails"
end

group :development do
  gem "web-console"
  gem "nokogiri"
  gem "sqlite3", ">= 2.1"
end

group :test do
  gem "capybara"
end
