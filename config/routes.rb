Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check
  # Database writes, background jobs and photo disk space; polled by script/uptime_check.sh
  get "healthcheck" => "healthchecks#show", as: :healthcheck
  mount MissionControl::Jobs::Engine, at: "/jobs"

  get "/manifest", to: "pwa/manifests#show", defaults: { format: :json }, as: :pwa_manifest
  # Rendered from app/views/pwa/service-worker.js.erb, so it can carry the deploy revision and
  # the cache names from app/javascript/offline_caches.js
  get "/service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Old addresses had a language prefix (/en/...): send them, and any bookmarks or search
  # results, to the same page without it. Permanent (301) so search engines move across.
  get "/en", to: redirect(status: 301) { |_params, req| req.query_string.present? ? "/?#{req.query_string}" : "/" }
  get "/en/*path", format: false, to: redirect(status: 301) { |params, req|
    "/#{params[:path]}#{"?#{req.query_string}" if req.query_string.present?}"
  }

  namespace :admin do
    get "map", to: "maps#show"
    delete "session", to: "sessions#destroy", as: :session
    get "stats", to: "stats#show", as: :stats
    resources :accounts, except: :show
    get  "map-points",         to: "map_points#new",     as: :new_map_points
    post "map-points/preview", to: "map_points#preview", as: :map_points_preview
    post "map-points",         to: "map_points#create",  as: :map_points
    resource :profile, only: [ :show, :update ], path: "my-account"
    resources :areas, param: :slug do
      resources :problems, only: :index
      resources :topos,    only: :index
      resources :photos,   only: [ :new, :create ]
      get  "map-editor",     to: "problems#map_editor",   as: :map_editor
      get  "location-check", to: "location_checks#show",  as: :location_check
      get  "boulder-editor", to: "boulders#editor",       as: :boulder_editor
      post "boulders",       to: "boulders#create",       as: :boulders
      post "boulders/placeholders", to: "boulders#placeholders", as: :boulder_placeholders
      post "boulders/listed", to: "boulders#listed", as: :listed_boulders
      get  "boulders",       to: "boulders#index"
      get  "problem-list",         to: "problem_lists#new",     as: :problem_list
      post "problem-list/preview", to: "problem_lists#preview", as: :problem_list_preview
      post "problem-list",         to: "problem_lists#create"
      get  "descriptions",         to: "problem_descriptions#new",     as: :problem_descriptions
      post "descriptions/preview", to: "problem_descriptions#preview", as: :problem_descriptions_preview
      post "descriptions",         to: "problem_descriptions#create"
      get    "parking",          to: "area_parking#index",  as: :parking
      get    "parking/new",      to: "area_parking#new",    as: :new_parking
      post   "parking",          to: "area_parking#create"
      get    "parking/:id/edit", to: "area_parking#edit",   as: :edit_parking
      patch  "parking/:id",      to: "area_parking#update", as: :parking_route
      delete "parking/:id",      to: "area_parking#destroy"
    end
    resources :problems, except: :index do
      patch :visibility, on: :member
    end
    resources :boulders, only: [ :update, :destroy ] do
      patch :visibility, on: :member
      patch :hull, on: :member
      patch :rename, on: :member
      patch :pin, on: :member
      patch :rock, on: :member
      patch :detach_name, on: :member
    end
    resources :circuits
    resources :imports do
      get "apply", on: :member
    end
    resources :topos do
      member do
        get   :workbench
        post  :quick_problem
        patch :boulder, action: :choose_boulder
        patch :replaces, action: :choose_replaced
        post  :bring_problems
        post  :swap
        post  :undo_swap
      end
    end
    resources :problem_imports
    resources :bleau_problems do
      member do
        post :toggle_ignore
      end
    end
    resources :lines
    resources :clusters, path: "groups", param: :slug, except: :show
    resources :pois
    resources :poi_routes
    resources :contribution_requests
    resources :contributions do
      member do
        post :create_problem
      end
      collection do
        post :bulk_close
      end
    end
    resources :photo_contributions, path: "photo-contributions", only: :index do
      post :review, on: :collection
    end
    resources :crag_suggestions, path: "crag-suggestions", only: [ :index, :show ] do
      member do
        post :accept
        post :close
      end
    end
    resources :articles, only: [ :index, :new, :create, :show, :destroy ] do
      member do
        post  :publish
        post  :send_back
        post  :unpublish
        patch :switch_link
        post  :replace_link
      end
    end
    resources :audits
    resources :redirects, only: :new
    resources :bulk_uploads, only: [ :new, :create ]

    get "mapping", to: "mapping#dashboard"
    get "docs", to: "docs#index"

    root "areas#index"
  end

  scope "articles" do
    scope "beginners-guide" do
      get "/", to: "articles#beginners_guide", as: :beginners_guide
      get "equipment", to: "articles#equipment", as: :equipment
      get "choose-area", to: "articles#choose_area", as: :choose_area
      get "choose-problems", to: "articles#choose_problems", as: :choose_problems
      get "climb-safely", to: "articles#climb_safely", as: :climb_safely
      get "rules", to: "articles#rules", as: :rules
      get "ticks", to: "articles#ticks", as: :ticks
    end
    scope "top-areas" do
      get "/", to: redirect("/dartmoor")
      get "level", to: redirect("/dartmoor"), as: :legacy_top_areas_level
      get "groups", to: redirect("/dartmoor"), as: :legacy_top_areas_groups
      get "beginner", to: redirect("/articles/beginners-guide/choose-area"), as: :legacy_top_areas_beginner
      get "train", to: "articles#top_areas_train", as: :top_areas_train
      get "dry_fast", to: "articles#top_areas_dry_fast", as: :top_areas_dry_fast
      get "sheltered", to: "articles#top_areas_sheltered", as: :top_areas_sheltered
    end
    # Guests' list articles, after the fixed pages above (Article::RESERVED_SLUGS)
    get ":slug", to: "articles#show", as: :article
    root to: "articles#index", as: :articles
  end

  # Where an invited guest writes their article: the token in the address is their only key
  scope "write/:token", module: :writing, as: :writing do
    get    "/",                 to: "articles#show"
    patch  "/",                 to: "articles#update"
    get    "preview",           to: "articles#preview", as: :preview
    post   "submit",            to: "articles#submit",  as: :submit
    post   "entries",           to: "entries#create",   as: :entries
    patch  "entries/:id",       to: "entries#update",   as: :entry
    delete "entries/:id",       to: "entries#destroy"
    post   "entries/:id/move",  to: "entries#move",     as: :move_entry
  end

  resources :reports

  # A renamed crag's or group's old address, on any of its public pages: before the routes
  # below, which would find nothing there
  old_slug = ->(req) { OldSlug.visible_record(req.path_parameters[:slug]).present? }
  { "/dartmoor" => "/dartmoor/:slug(/*rest)", "/map" => "/map/:slug", "/mapping/map" => "/mapping/map/:slug" }.each do |prefix, path|
    get path, to: "old_slugs#show", format: false, defaults: { prefix: prefix }, constraints: old_slug
  end

  namespace :mapping do
    resources :problems, only: [ :show, :index ]
    resources :contributions, only: [ :show, :new, :create ]
    resources :photo_contributions, path: "photos", only: [ :new, :create ]
    resources :crag_suggestions, path: "crags", only: [ :new, :create, :show ]
    resources :requests, controller: "contribution_requests", only: [ :index ]
    get "map(/:slug)", to: "/map#index", as: :map, defaults: { contribute: true }
    get "/", to: "areas#index"
  end
  get "contribute/map", to: redirect("/mapping/map"), as: :map_contribute_legacy_redirect # can be removed as soon as 2024-01-01

  scope "dartmoor" do
    resources :circuits, only: [ :show, :index ]
    resources :problems, only: [ :index ]

    get "/levels", to: "areas#levels", as: :areas_levels

    get ":slug/offline-data", to: "areas/offline_data#show", as: :area_offline_data
    get ":slug/:id", to: "problems#show", as: :area_problem, id: /\d.*/
    get ":slug/map", to: redirect("/map/%{slug}"), as: :map_area_legacy_redirect
    get ":slug/problems", to: "areas#problems", as: :area_problems
    get ":slug/boulders", to: "areas#boulders", as: :area_boulders
    get ":slug/print", to: "areas#print", as: :area_print
    # A crag group's page shares /dartmoor/<slug> with the crags (slugs can't clash)
    get ":slug", to: "clusters#show", as: :cluster, constraints: ->(req) { Cluster.exists?(slug: req.path_parameters[:slug].to_s.downcase) }
    get ":slug", to: "areas#show", as: :area

    get "/", to: "areas#index", as: :areas
  end

  get "map(/:slug)", to: "map#index", as: :map
  # The old "app" page advertised the upstream (Fontainebleau-only) mobile apps.
  get "app", to: redirect("/map")
  get "privacy", to: "pages#privacy", as: :privacy
  # Debug page for the offline feature: shows service worker + cache state so
  # field failures can be reported with a single screenshot.
  get "offline-status", to: "pages#offline_status", as: :offline_status
  # "My downloads": save, update and remove areas for offline use.
  get "downloads", to: "pages#downloads", as: :downloads
  get "about", to: "pages#about", as: :about
  get "support", to: "pages#support", as: :support
  get "ethics", to: "pages#ethics", as: :ethics
  get "contribute", to: "pages#contribute", as: :contribute
  get "map-data", to: "map_data#index", as: :map_data
  get "area-labels", to: "area_labels#index", as: :area_labels
  resources :redirects, only: :new # useful for redirects where we only know the problem_id or area_id, eg. mapbox

  # Permalinks (don't remove!)
  get "/p/:id", to: "welcome#problem_permalink", as: :problem_permalink # used by the apps to redirect to a problem webpage

  # Open data: full problems dataset as CSV. Non-localized so the URL is stable.
  # Development-only until the contributors have agreed the CC0 license — do not
  # expose in production before that's confirmed.
  if Rails.env.local?
    get "/data/problems.csv", to: "open_data#problems", as: :open_data_problems
  end

  # French support was removed (the translations described Fontainebleau, not Dartmoor).
  # Send any old /fr links to the English equivalent.
  get "/fr(/*path)", to: redirect(status: 301) { |params, _req| "/#{params[:path]}" }, format: false

  # Deprecated
  namespace :api do
    namespace :v1 do
      resources :topos, only: :show
      resources :areas, only: [] do # only the nested topos list exists
        resources :topos, only: :index
      end
    end
  end

  get "search", to: "search#search", as: :search
  get "sitemap.xml", to: "sitemaps#show", as: :sitemap, format: false, defaults: { format: :xml }
  root to: "welcome#index"

  # =============
  # Proxy routes
  # =============
  # Use proxy mode (=streaming) instead of redirects to allow CDNs to easily cache our assets
  # inspired by https://edgeguides.rubyonrails.org/active_storage_overview.html#putting-a-cdn-in-front-of-active-storage
  # more info: https://github.com/rails/rails/tree/main/activestorage/app/controllers

  # Guessable urls (used by the mobile apps)
  get "/proxy/topos/:id", to: "proxy#show", as: :topo_proxy

  # Content-Security-Policy violation reports (see config/initializers/content_security_policy.rb)
  post "/csp-violations", to: "csp_reports#create", as: :csp_reports

  # General solution
  direct :cdn_image do |model, options|
    expires_in = options.delete(:expires_in) { ActiveStorage.urls_expire_in }
    options = options.merge(host: Rails.application.config.asset_host) unless Rails.env.local?

    if model.respond_to?(:signed_id)
      route_for(
        :rails_service_blob_proxy,
        model.signed_id(expires_in: expires_in),
        model.filename,
        options
      )
    else
      signed_blob_id = model.blob.signed_id(expires_in: expires_in)
      variation_key  = model.variation.key
      filename       = model.blob.filename

      route_for(
        :rails_blob_representation_proxy,
        signed_blob_id,
        variation_key,
        filename,
        options
      )
    end
  end
end
