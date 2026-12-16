require "test_helper"
require "csv"

class Admin::ProblemDescriptionsControllerTest < ActionDispatch::IntegrationTest
  AREA_ADMIN = AdminUser.new(username: "local", role: "area_admin", areas: [ "mine" ])

  # Bypass HTTP-basic admin auth without depending on credentials (so it works in CI too).
  setup do
    Admin::BaseController.class_eval do
      alias_method :_real_authenticate, :authenticate
      alias_method :_real_current_admin_user, :current_admin_user
      def authenticate = true
      define_method(:current_admin_user) { AREA_ADMIN }
    end

    @mine = Area.create!(name: "Mine", slug: "mine", published: true)
    @theirs = Area.create!(name: "Theirs", slug: "theirs", published: true)
    @crack = @mine.problems.create!(name: "Old Crack", grade: "4+", steepness: "wall", description: "Already written")
    @slab = @mine.problems.create!(name: "=Slab", grade: "3", steepness: "slab")
    @other = @theirs.problems.create!(name: "Not yours", grade: "5", steepness: "wall")
  end

  teardown do
    Admin::BaseController.class_eval do
      alias_method :authenticate, :_real_authenticate
      alias_method :current_admin_user, :_real_current_admin_user
      remove_method :_real_authenticate
      remove_method :_real_current_admin_user
    end
  end

  def upload(text, encoding: "UTF-8")
    bytes = text.encode(encoding)
    file = Rack::Test::UploadedFile.new(StringIO.new(bytes.b), "text/csv", original_filename: "sheet.csv")
    post admin_area_problem_descriptions_preview_path(area_slug: "mine"), params: { file: file }
  end

  test "the page loads with a download link and an upload form" do
    get admin_area_problem_descriptions_path(area_slug: "mine")

    assert_response :success
    assert_select "a[href=?]", admin_area_problem_descriptions_path(area_slug: "mine", format: :csv)
    assert_select "input[type=file][name=file]"
  end

  test "the download lists the area's problems, with a byte-order mark and formulas defused" do
    get admin_area_problem_descriptions_path(area_slug: "mine", format: :csv)

    assert_response :success
    assert_match "mine-problem-descriptions.csv", response.headers["Content-Disposition"]
    body = response.body.force_encoding("UTF-8")
    assert body.start_with?("﻿")
    rows = CSV.parse(body.delete_prefix("﻿"), headers: true)
    assert_equal ProblemDescriptionsCsv::HEADERS, rows.headers
    assert_equal [ @crack.id, @slab.id ].map(&:to_s).sort, rows.map { |row| row["id"] }.sort
    assert_equal "'=Slab", rows.find { |row| row["id"] == @slab.id.to_s }["name"]
  end

  test "area admins can't download or upload another area's problems" do
    get admin_area_problem_descriptions_path(area_slug: "theirs", format: :csv)
    assert_redirected_to admin_root_path

    post admin_area_problem_descriptions_path(area_slug: "theirs"), params: { text: "id,description\n#{@other.id},Mine now\n" }
    assert_redirected_to admin_root_path
    assert_nil @other.reload.description
  end

  test "preview shows only the changes, skips foreign ids and saves nothing" do
    upload "id,name,description\n#{@crack.id},Old Crack,Already written\n#{@slab.id},=Slab,\"Step up.\nThen balance.\"\n" \
           "#{@other.id},Not yours,Sneaky\n,,\n"

    assert_response :success
    assert_select "input[type=checkbox][name='apply[]']", 1
    assert_select "input[type=checkbox][name='apply[]'][value=?]", @slab.id.to_s
    assert_select "li", text: /no problem ##{@other.id} in Mine/
    assert_nil @slab.reload.description
  end

  test "saving writes the ticked descriptions and leaves blanks alone" do
    text = "id,description\n#{@crack.id},\n#{@slab.id},\"'-Step up.\r\nThen balance.\"\n"
    post admin_area_problem_descriptions_path(area_slug: "mine"), params: { text: text, apply: [ @slab.id ] }

    assert_redirected_to admin_area_problems_path(area_slug: "mine")
    assert_equal "-Step up.\nThen balance.", @slab.reload.description
    assert_equal "Already written", @crack.reload.description
  end

  test "unticked changes are not saved" do
    post admin_area_problem_descriptions_path(area_slug: "mine"), params: { text: "id,description\n#{@slab.id},New\n" }

    assert_nil @slab.reload.description
    assert_equal "No descriptions changed.", flash[:notice]
  end

  test "Windows-1252 and semicolon-separated files from Excel are read" do
    upload "id;description\n#{@slab.id};Café arête – ‘nice’\n", encoding: "Windows-1252"

    assert_response :success
    assert_select "td", text: "Café arête – ‘nice’"
  end

  test "a file without id and description columns is refused" do
    upload "name,notes\nOld Crack,hello\n"

    assert_redirected_to admin_area_problem_descriptions_path(area_slug: "mine")
    assert_match(/id column and a description column/, flash[:error])
  end

  test "a description saved from a browser form, with CRLF line breaks, is not shown as a change" do
    @crack.update!(description: "Line one\r\nLine two")
    upload "id,description\n#{@crack.id},\"Line one\nLine two\"\n"

    assert_select "input[type=checkbox][name='apply[]']", 0
  end

  test "a repeated id is skipped" do
    upload "id,description\n#{@slab.id},One\n#{@slab.id},Two\n"

    assert_select "input[type=checkbox][name='apply[]']", 1
    assert_select "li", text: /already on line 2/
  end
end
