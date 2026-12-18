require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  test "drops submissions that fill the honeypot" do
    get new_report_url
    honeypot = css_select("input[name][tabindex='-1']").map { |input| input["name"] }.find { |name| !name.include?("[") }
    assert honeypot, "form should carry the invisible_captcha honeypot"

    travel 10.seconds do
      assert_no_difference "Contribution.count" do
        post reports_url, params: { honeypot => "spam", contribution: { comment: "Buy now" } }
      end
    end
  end

  # The hidden fields a freshly loaded form carries (spinner etc.), as offline_reports.js sends them.
  def fresh_form_fields(**query)
    get new_report_url(**query)
    css_select("form[data-report-form-target=form] input[type=hidden][name]").to_h { |input| [ input["name"], input["value"].to_s ] }
  end

  setup do
    # Several tests post more than the five reports an IP may send in ten minutes
    Rack::Attack.reset!
    @area = Area.create!(name: "Report Tor", slug: "report-tor", published: true)
    @problem = @area.problems.create!(name: "Flagpole", grade: "5", steepness: "wall")
  end

  test "the form names the problem a report is about" do
    fields = fresh_form_fields(problem_id: @problem.id)
    assert_equal @problem.id.to_s, fields["contribution[problem_id]"]
    assert_select "[data-report-form-target=aboutName]", text: "Flagpole 5"
  end

  test "problem pages link to a report about that problem" do
    get area_problem_path(@area, @problem)
    assert_select "a[href=?]", new_report_path(problem_id: @problem.id)
  end

  test "a JSON submission saves the report against its problem" do
    fields = fresh_form_fields
    travel 10.seconds do
      assert_difference "Contribution.count", 1 do
        post reports_url, headers: { "Accept" => "application/json" },
          params: fields.merge("contribution[comment]" => "Grade is wrong", "contribution[problem_id]" => @problem.id.to_s)
      end
    end
    assert_response :created
    assert_equal @problem, Contribution.last.problem
    assert_equal "Grade is wrong", Contribution.last.comment
  end

  test "an unknown problem id is ignored rather than failing" do
    fields = fresh_form_fields
    travel 10.seconds do
      post reports_url, headers: { "Accept" => "application/json" },
        params: fields.merge("contribution[comment]" => "Hmm", "contribution[problem_id]" => "999999999")
    end
    assert_response :created
    assert_nil Contribution.last.problem
  end

  # offline_reports.js retries a send whose reply never arrived, though the server may have
  # saved it. The report's client key, made once in the browser, turns the retry into a no-op.
  test "a report sent twice with the same client key is saved and emailed once" do
    params = { "contribution[comment]" => "Grade is wrong", "contribution[client_key]" => "3f1c2a9e-key" }

    assert_difference "Contribution.count", 1 do
      assert_enqueued_emails 1 do
        2.times do
          fields = fresh_form_fields
          travel 10.seconds do
            post reports_url, headers: { "Accept" => "application/json" }, params: fields.merge(params)
          end
          assert_response :created
        end
      end
    end
    assert_equal "3f1c2a9e-key", Contribution.last.client_key
  end

  test "reports without a client key are never treated as repeats" do
    assert_difference "Contribution.count", 2 do
      2.times do
        fields = fresh_form_fields
        travel 10.seconds do
          post reports_url, headers: { "Accept" => "application/json" },
            params: fields.merge("contribution[comment]" => "Same words")
        end
      end
    end
  end

  test "JSON says so when the spam checks reject a report" do
    fields = fresh_form_fields
    assert_no_difference "Contribution.count" do
      post reports_url, headers: { "Accept" => "application/json" },
        params: fields.merge("contribution[comment]" => "Too quick")
    end
    assert_response :unprocessable_entity
    assert_equal [ "too_fast" ], response.parsed_body["errors"]
  end
end
