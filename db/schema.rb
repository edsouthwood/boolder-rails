# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_31_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_stat_statements"
  enable_extension "pg_trgm"
  enable_extension "postgis"
  enable_extension "unaccent"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", precision: nil, null: false
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_accounts", force: :cascade do |t|
    t.string "username", null: false
    t.string "password_digest", null: false
    t.string "role", default: "area_admin", null: false
    t.string "area_slugs", default: [], null: false, array: true
    t.integer "session_version", default: 0, null: false
    t.datetime "disabled_at"
    t.datetime "last_signed_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["username"], name: "index_admin_accounts_on_username", unique: true
  end

  create_table "areas", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "published", default: false, null: false
    t.string "slug"
    t.string "tags", default: [], null: false, array: true
    t.string "short_name"
    t.integer "priority", limit: 2, default: 3, null: false
    t.text "description_fr"
    t.text "description_en"
    t.text "warning_fr"
    t.text "warning_en"
    t.integer "bleau_area_id"
    t.integer "cluster_id"
    t.index ["cluster_id"], name: "index_areas_on_cluster_id"
    t.index ["slug"], name: "index_areas_on_slug", unique: true
    t.index ["tags"], name: "index_areas_on_tags", using: :gin
  end

  create_table "article_entries", force: :cascade do |t|
    t.bigint "article_id", null: false
    t.bigint "problem_id"
    t.integer "position", null: false
    t.text "reason"
    t.string "caption"
    t.string "photo_credit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_id", "problem_id"], name: "index_article_entries_on_article_id_and_problem_id", unique: true
    t.index ["problem_id"], name: "index_article_entries_on_problem_id"
  end

  create_table "articles", force: :cascade do |t|
    t.string "title"
    t.string "summary"
    t.text "intro"
    t.text "closing"
    t.string "writer_name", null: false
    t.string "writer_bio"
    t.string "writer_email"
    t.text "writer_note"
    t.text "moderator_note"
    t.string "state", default: "draft", null: false
    t.string "slug"
    t.string "token", null: false
    t.datetime "link_disabled_at"
    t.datetime "rights_confirmed_at"
    t.datetime "submitted_at"
    t.datetime "published_at"
    t.string "reviewed_by"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_articles_on_slug", unique: true
    t.index ["state"], name: "index_articles_on_state"
    t.index ["token"], name: "index_articles_on_token", unique: true
  end

  create_table "audits", force: :cascade do |t|
    t.integer "auditable_id"
    t.string "auditable_type"
    t.integer "associated_id"
    t.string "associated_type"
    t.integer "user_id"
    t.string "user_type"
    t.string "username"
    t.string "action"
    t.jsonb "audited_changes"
    t.integer "version", default: 0
    t.string "comment"
    t.string "remote_address"
    t.string "request_uuid"
    t.datetime "created_at"
    t.index ["associated_type", "associated_id"], name: "associated_index"
    t.index ["auditable_type", "auditable_id", "version"], name: "auditable_index"
    t.index ["created_at"], name: "index_audits_on_created_at"
    t.index ["request_uuid"], name: "index_audits_on_request_uuid"
    t.index ["user_id", "user_type"], name: "user_index"
  end

  create_table "bleau_areas", force: :cascade do |t|
    t.string "slug"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.string "category"
    t.index ["slug"], name: "index_bleau_areas_on_slug", unique: true
  end

  create_table "bleau_problems", force: :cascade do |t|
    t.string "name"
    t.string "grade"
    t.string "steepness"
    t.boolean "sit_start"
    t.string "tags", default: [], null: false, array: true
    t.bigint "bleau_circuit_id"
    t.string "circuit_number"
    t.string "circuit_letter"
    t.integer "ascents"
    t.integer "ratings"
    t.decimal "ratings_average"
    t.bigint "bleau_area_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "ignore", default: false
    t.integer "related_ids", default: [], array: true
    t.index ["bleau_area_id"], name: "index_bleau_problems_on_bleau_area_id"
    t.index ["bleau_circuit_id"], name: "index_bleau_problems_on_bleau_circuit_id"
  end

  create_table "boulders", force: :cascade do |t|
    t.geography "polygon", limit: {srid: 4326, type: "st_polygon", geographic: true}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "area_id"
    t.boolean "ignore_for_area_hull", default: false, null: false
    t.string "name"
    t.boolean "hidden", default: false, null: false
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}
    t.boolean "placeholder", default: false, null: false
    t.uuid "rock_id"
    t.index "area_id, lower((name)::text)", name: "index_boulders_on_area_id_and_lower_name", unique: true, where: "(name IS NOT NULL)"
    t.index ["area_id"], name: "index_boulders_on_area_id"
    t.index ["hidden"], name: "index_boulders_on_hidden", where: "hidden"
    t.index ["rock_id"], name: "index_boulders_on_rock_id", where: "(rock_id IS NOT NULL)"
  end

  create_table "circuits", force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "risk", limit: 2
  end

  create_table "clusters", force: :cascade do |t|
    t.string "name"
    t.integer "main_area_id"
    t.geography "center", limit: {srid: 4326, type: "st_point", geographic: true}
    t.geography "sw", limit: {srid: 4326, type: "st_point", geographic: true}
    t.geography "ne", limit: {srid: 4326, type: "st_point", geographic: true}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug"
    t.text "description"
    t.index ["slug"], name: "index_clusters_on_slug", unique: true
  end

  create_table "contribution_requests", force: :cascade do |t|
    t.string "what", null: false
    t.string "state", null: false
    t.geography "location_estimated", limit: {srid: 4326, type: "st_point", geographic: true}
    t.bigint "problem_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "comment"
    t.index ["problem_id"], name: "index_contribution_requests_on_problem_id"
    t.index ["state"], name: "index_contribution_requests_on_state"
    t.index ["what"], name: "index_contribution_requests_on_what"
  end

  create_table "contributions", force: :cascade do |t|
    t.bigint "problem_id"
    t.text "comment"
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "contributor_name"
    t.string "contributor_email"
    t.string "state", default: "pending", null: false
    t.string "problem_name"
    t.string "problem_url"
    t.string "ukc_url"
    t.json "line_coordinates"
    t.bigint "existing_topo_id"
    t.text "moderator_note"
    t.datetime "accepted_at"
    t.datetime "closed_at"
    t.string "reviewed_by"
    t.json "start_holds"
    t.json "excluded_areas"
    t.bigint "area_id"
    t.string "area_name"
    t.bigint "merge_topo_id"
    t.bigint "crag_suggestion_id"
    t.string "client_key"
    t.index ["area_id"], name: "index_contributions_on_area_id"
    t.index ["client_key"], name: "index_contributions_on_client_key", unique: true, where: "(client_key IS NOT NULL)"
    t.index ["crag_suggestion_id"], name: "index_contributions_on_crag_suggestion_id"
    t.index ["merge_topo_id"], name: "index_contributions_on_merge_topo_id"
    t.index ["problem_id"], name: "index_contributions_on_problem_id"
    t.index ["state"], name: "index_contributions_on_state"
  end

  create_table "crag_suggestions", force: :cascade do |t|
    t.string "name", null: false
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}, null: false
    t.text "access_notes"
    t.string "contributor_name"
    t.string "contributor_email"
    t.string "state", default: "pending", null: false
    t.string "reviewed_by"
    t.datetime "reviewed_at"
    t.text "moderator_note"
    t.bigint "area_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["area_id"], name: "index_crag_suggestions_on_area_id"
    t.index ["state"], name: "index_crag_suggestions_on_state"
  end

  create_table "imports", force: :cascade do |t|
    t.datetime "applied_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "lines", force: :cascade do |t|
    t.json "coordinates"
    t.bigint "problem_id"
    t.bigint "topo_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "start_holds"
    t.json "excluded_areas"
    t.bigint "reference_contribution_id"
    t.bigint "reference_line_id"
    t.json "start_areas"
    t.index ["problem_id"], name: "index_lines_on_problem_id"
    t.index ["reference_contribution_id"], name: "index_lines_on_reference_contribution_id"
    t.index ["reference_line_id"], name: "index_lines_on_reference_line_id"
    t.index ["topo_id"], name: "index_lines_on_topo_id"
  end

  create_table "old_slugs", force: :cascade do |t|
    t.string "slug", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.index ["record_type", "record_id"], name: "index_old_slugs_on_record"
    t.index ["slug"], name: "index_old_slugs_on_slug", unique: true
  end

  create_table "page_views", force: :cascade do |t|
    t.date "day", null: false
    t.string "kind", null: false
    t.bigint "area_id", default: 0, null: false
    t.bigint "problem_id", default: 0, null: false
    t.integer "views", default: 0, null: false
    t.index ["area_id", "day"], name: "index_page_views_on_area_id_and_day"
    t.index ["day", "kind", "area_id", "problem_id"], name: "index_page_views_on_day_and_page", unique: true
  end

  create_table "photo_contributions", force: :cascade do |t|
    t.bigint "area_id"
    t.bigint "boulder_id"
    t.bigint "topo_id"
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}
    t.string "location_source"
    t.float "heading"
    t.string "contributor_name"
    t.string "contributor_email"
    t.text "comment"
    t.string "state", default: "pending", null: false
    t.string "batch"
    t.string "reviewed_by"
    t.datetime "reviewed_at"
    t.text "moderator_note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "boulder_chosen", default: false, null: false
    t.bigint "gps_boulder_id"
    t.bigint "crag_suggestion_id"
    t.index ["area_id"], name: "index_photo_contributions_on_area_id"
    t.index ["batch"], name: "index_photo_contributions_on_batch"
    t.index ["boulder_id"], name: "index_photo_contributions_on_boulder_id"
    t.index ["crag_suggestion_id"], name: "index_photo_contributions_on_crag_suggestion_id"
    t.index ["gps_boulder_id"], name: "index_photo_contributions_on_gps_boulder_id"
    t.index ["state"], name: "index_photo_contributions_on_state"
    t.index ["topo_id"], name: "index_photo_contributions_on_topo_id"
  end

  create_table "poi_routes", force: :cascade do |t|
    t.integer "distance", null: false
    t.string "transport", null: false
    t.bigint "area_id"
    t.bigint "poi_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.geography "path", limit: {srid: 4326, type: "line_string", geographic: true}
    t.index ["area_id"], name: "index_poi_routes_on_area_id"
    t.index ["poi_id"], name: "index_poi_routes_on_poi_id"
  end

  create_table "pois", force: :cascade do |t|
    t.string "name"
    t.string "short_name"
    t.string "google_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "poi_type", default: "parking", null: false
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}
  end

  create_table "problems", force: :cascade do |t|
    t.string "name"
    t.string "grade"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.geography "location", limit: {srid: 4326, type: "st_point", geographic: true}
    t.bigint "circuit_id"
    t.string "circuit_number"
    t.string "steepness", null: false
    t.integer "height"
    t.bigint "area_id"
    t.integer "bleau_info_id"
    t.string "landing"
    t.boolean "featured", default: false, null: false
    t.bigint "parent_id"
    t.decimal "ratings_average"
    t.integer "ratings"
    t.integer "ascents"
    t.integer "popularity"
    t.string "circuit_letter"
    t.boolean "sit_start", default: false, null: false
    t.boolean "has_line", default: false, null: false
    t.string "ukc_url"
    t.text "description"
    t.bigint "boulder_id"
    t.boolean "hidden", default: false, null: false
    t.boolean "location_estimated", default: false, null: false
    t.index ["area_id"], name: "index_problems_on_area_id"
    t.index ["boulder_id"], name: "index_problems_on_boulder_id"
    t.index ["circuit_id"], name: "index_problems_on_circuit_id"
    t.index ["grade"], name: "index_problems_on_grade"
    t.index ["has_line"], name: "index_problems_on_has_line"
    t.index ["hidden"], name: "index_problems_on_hidden", where: "hidden"
    t.index ["location"], name: "index_problems_on_location", using: :gist
  end

  create_table "topos", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "published", default: true, null: false
    t.json "metadata"
    t.integer "boulder_id"
    t.integer "position"
    t.bigint "area_id"
    t.boolean "uncropped", default: true, null: false
    t.index ["area_id"], name: "index_topos_on_area_id"
    t.index ["boulder_id", "position"], name: "index_topos_on_boulder_id_and_position", unique: true
    t.index ["boulder_id"], name: "index_topos_on_boulder_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "article_entries", "articles"
  add_foreign_key "article_entries", "problems", on_delete: :nullify
  add_foreign_key "boulders", "areas"
  add_foreign_key "contributions", "areas", on_delete: :nullify
  add_foreign_key "contributions", "crag_suggestions"
  add_foreign_key "contributions", "topos", column: "merge_topo_id", on_delete: :nullify
  add_foreign_key "crag_suggestions", "areas", on_delete: :nullify
  add_foreign_key "lines", "contributions", column: "reference_contribution_id", on_delete: :nullify
  add_foreign_key "lines", "lines", column: "reference_line_id", on_delete: :nullify
  add_foreign_key "photo_contributions", "areas"
  add_foreign_key "photo_contributions", "boulders", column: "gps_boulder_id", on_delete: :nullify
  add_foreign_key "photo_contributions", "boulders", on_delete: :nullify
  add_foreign_key "photo_contributions", "crag_suggestions"
  add_foreign_key "photo_contributions", "topos", on_delete: :nullify
  add_foreign_key "problems", "areas"
  add_foreign_key "problems", "boulders", on_delete: :nullify
  add_foreign_key "topos", "areas"
end
