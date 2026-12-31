# frozen_string_literal: true

require "test_helper"

class DashboardTest < ActionDispatch::IntegrationTest
  include FlightRecorder::Engine.routes.url_helpers

  User = Struct.new(:id)

  setup do
    FlightRecorder.config.authenticate = ->(_request) { User.new(1) }
    FlightRecorder.config.replay_models = [ OTHER_MODEL ]
  end

  test "every route answers 403 without authenticate" do
    call = record_booking
    replay = call.replays.create!(uid: SecureRandom.uuid, model: OTHER_MODEL)
    requests = {
      [ :get, "/" ] => {}, [ :get, "/traces" ] => {}, [ :get, "/traces/:trace_uid" ] => { trace_uid: call.trace_uid },
      [ :get, "/calls/:uid" ] => { uid: call.uid }, [ :post, "/calls/:uid/case" ] => { uid: call.uid },
      [ :post, "/calls/:call_uid/replays" ] => { call_uid: call.uid }, [ :get, "/replays/:uid" ] => { uid: replay.uid },
      [ :get, "/assets/:name" ] => { name: "flight_recorder.js" }
    }
    routes = FlightRecorder::Engine.routes.routes.map { |route| [ route.verb.downcase.to_sym, route.path.spec.to_s.delete_suffix("(.:format)") ] }
    assert_equal routes.sort, requests.keys.sort, "A route is missing from this test"

    [ nil, ->(_request) { false }, ->(_request) { raise "Broken" } ].each do |authenticate|
      FlightRecorder.config.authenticate = authenticate
      requests.each do |(verb, pattern), parts|
        path = parts.reduce(pattern) { |text, (name, value)| text.sub(":#{name}", value) }
        public_send(verb, "/flight_recorder#{path}", params: { model: OTHER_MODEL })
        assert_response :forbidden, "#{verb} #{pattern}"
        assert_not_includes response.body, "Berlin"
      end
    end
    assert_equal 1, FlightRecorder::Replay.count
  end

  test "a script in a prompt is shown as text" do
    script = "<script>alert(1)</script>"
    Booking.result = script
    stub_replies tool_call(:booking, city: script), script
    record { booking_chat.with_instructions(script).ask(script) }

    call = first_call
    replay = call.replays.create!(uid: "r", model: OTHER_MODEL, status: "diverged", output: script,
                                  divergence: { name: script, arguments: { a: script } }, error_class: "E", error_message: script)
    [ traces_path, trace_path(call.trace_uid), call_path(call), replay_path(replay) ].each do |path|
      get path
      assert_response :success
      assert_not_includes response.body, script, path
      assert_includes response.body, "&lt;script&gt;alert(1)", path
    end
  end

  test "a policy forbids inline scripts and framing" do
    get traces_path
    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "script-src 'self'"
    assert_includes policy, "frame-ancestors 'none'"
    assert_not_includes policy, "unsafe"
    assert_includes policy, "'nonce-#{css_select('meta[name="csp-nonce"]').first["content"]}'"
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_empty css_select("[style], [onclick], script:not([src]), style")
  end

  test "lists traces and filters them" do
    record_booking
    stub_replies RubyLLM::ServerError.new("Down")
    assert_raises(RubyLLM::ServerError) { RubyLLM.chat(model: OTHER_MODEL).ask("Hi") }
    perform_enqueued_jobs

    { {} => 2, { model: MODEL } => 1, { model: "none" } => 0, { errors: "1" } => 1, { agent: "X" } => 0,
      { from: Date.current.iso8601 } => 2, { to: Date.yesterday.iso8601 } => 0, { from: "nonsense" } => 2,
      { model: { "a" => "b" } } => 2, { before: "nonsense_1" } => 2 }.each do |params, expected|
      get traces_path, params: params
      assert_response :success
      assert_equal expected, css_select("table.list tbody tr").size, params.inspect
    end
  end

  test "pages through all traces once" do
    now = Time.current.change(usec: 0)
    120.times { |index| create_call("t#{index}", now - (index / 10)) }

    seen = []
    path = traces_path
    while path
      get path
      seen.concat(css_select(".list .uid").map(&:text))
      path = css_select(".pages a").first&.attr("href")
    end
    assert_equal 120, seen.size
    assert_equal 120, seen.uniq.size
  end

  test "pages through a long trace once" do
    now = Time.current.change(usec: 0)
    120.times { |index| create_call("long", now + index) }

    sizes = [ 0, 50, 100 ].map do |offset|
      get trace_path("long", offset:)
      css_select("article.call").size
    end
    assert_equal [ 50, 50, 20 ], sizes
  end

  test "opens traces with unusual IDs and answers 404 for unknown ones" do
    [ "workflow:a/b", "workflow:v1.2.json", "workflow:50% ü?#&" ].each do |uid|
      create_call(uid, Time.current)
      get trace_path(uid)
      assert_response :success, uid
      assert_equal uid, css_select("p.uid").text
    end
    [ trace_path("nope"), call_path("nope"), replay_path("nope"), "/flight_recorder/assets/..%2F..%2Fsecrets.yml" ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "starts a replay and shows its result" do
    call = record_booking
    assert_enqueued_with(job: FlightRecorder::ReplayJob) { post call_replays_path(call), params: { model: OTHER_MODEL } }
    replay = FlightRecorder::Replay.sole
    assert_redirected_to replay_path(replay)

    get replay_path(replay)
    assert_equal replay_path(replay), css_select("[data-poll]").first["data-poll"]

    stub_replies "A new answer", cost: 0.5
    perform_enqueued_jobs
    get replay_path(replay)
    assert_empty css_select("[data-poll]")
    assert_includes response.body, "A new answer"
    assert_includes response.body, "$0.5"
  end

  test "refuses a model that is not on the list" do
    call = record_booking
    [ "gpt-5.5-pro", nil, [ OTHER_MODEL ] ].each do |model|
      assert_no_enqueued_jobs { post call_replays_path(call), params: { model: } }
      assert_response :unprocessable_content
    end
    assert_equal 0, FlightRecorder::Replay.count
  end

  test "limits replays per user" do
    call = record_booking
    FlightRecorder.config.replays_per_minute = 3
    codes = Array.new(4) { post(call_replays_path(call), params: { model: OTHER_MODEL }) }
    assert_equal [ 303, 303, 303, 429 ], codes
    assert_equal "60", response.headers["Retry-After"]

    FlightRecorder.config.authenticate = ->(_request) { User.new(2) }
    assert_equal 303, post(call_replays_path(call), params: { model: OTHER_MODEL })

    travel 61.seconds
    FlightRecorder.config.authenticate = ->(_request) { User.new(1) }
    assert_equal 303, post(call_replays_path(call), params: { model: OTHER_MODEL })
  end

  test "a replay that cannot be queued says so" do
    call = record_booking
    with_adapter(FlightRecorder::ReplayJob, DownAdapter.new) do
      post call_replays_path(call), params: { model: OTHER_MODEL }
    end
    follow_redirect!
    assert_includes response.body, "could not be queued"
    assert_empty css_select("[data-poll]")
  end

  test "explains why a call cannot be replayed" do
    FlightRecorder.config.max_content_bytes = 5
    call = record_booking
    get call_path(call)
    assert_equal 1, css_select("button[disabled]").size
    assert_includes css_select("#replay-reason").text, "max_content_bytes"

    post call_replays_path(call), params: { model: OTHER_MODEL }
    assert_response :unprocessable_content
  end

  test "a replay whose worker died stops polling" do
    replay = record_booking.replays.create!(uid: "dead", model: OTHER_MODEL, status: "running")
    travel 16.minutes
    get replay_path(replay)
    assert_empty css_select("[data-poll]")
    assert_includes response.body, "The worker probably stopped"
  end

  test "downloads a case and reports a missing answer" do
    call = record_booking
    post case_call_path(call), params: { name: "Berlin / table", expected_output: "Booked" }
    assert_response :success
    assert_match(/attachment; filename="berlin-table.yml"/, response.headers["Content-Disposition"])
    assert_equal "Berlin / table", YAML.safe_load(response.body)["cases"].sole["name"]

    post case_call_path(call), params: { name: "x", expected_output: "" }
    assert_response :unprocessable_content
    assert_equal "x", css_select("#name").first["value"]
  end

  test "posts need a CSRF token" do
    call = record_booking
    ActionController::Base.allow_forgery_protection = true
    [ call_replays_path(call), case_call_path(call) ].each do |path|
      post path, params: { model: OTHER_MODEL, name: "x", expected_output: "y" }
      assert_response :unprocessable_content
    end
    assert_equal 0, FlightRecorder::Replay.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "a null byte is not an error" do
    get root_path(agent: "a\0", model: "\0", before: "\0")
    assert_response :success
    [ trace_path("run\0"), call_path("x\0") ].each do |path|
      get path
      assert_response :not_found
    end
  end

  test "a form posts with its token and the page's origin" do
    call = record_booking
    ActionController::Base.allow_forgery_protection = true
    get call_path(call)
    assert_equal "same-origin", response.headers["Referrer-Policy"], "Another policy can turn the origin into null"

    token = css_select("form[action$=replays] input[name=authenticity_token]").first["value"]
    post call_replays_path(call), params: { model: OTHER_MODEL, authenticity_token: token },
                                  headers: { "Origin" => "http://www.example.com" }
    assert_response :see_other
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "serves its own files" do
    %w[flight_recorder.css flight_recorder.js turbo.js].each do |name|
      get dashboard_asset_path(name)
      assert_response :success
      assert_match(%r{text/(css|javascript)}, response.media_type)
    end
  end

  test "an empty dashboard explains what to do" do
    get traces_path
    assert_includes css_select(".empty").text, "No calls recorded yet"
  end

  private

  def create_call(trace_uid, started_at)
    FlightRecorder::Call.create!(uid: SecureRandom.uuid, trace_uid:, provider: "openai", model: MODEL, started_at:,
                                 input_messages: [], tool_definitions: [], tool_call_ids: [], duration_ms: 1)
  end
end
