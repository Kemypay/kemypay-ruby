# frozen_string_literal: true

require_relative "test_helper"

class RequestorTest < Minitest::Test
  include KemypayTestHelpers

  def test_headers_of_every_call
    http = FakeHttp.new.ok(session_data)
    client(http).payment_sessions.retrieve(SESSION_ID)
    headers = http.last.headers
    assert_equal "Bearer #{SECRET}", headers["Authorization"]
    assert_equal "application/json", headers["Accept"]
    assert_match(%r{\AKemyPay-SDK/ruby/#{Regexp.escape(Kemypay::VERSION)} Ruby/}, headers["User-Agent"])
    assert_equal "kemypay-ruby/#{Kemypay::VERSION}", headers["X-KemyPay-Client"]
    assert_match(/\Areq_[0-9a-f]{24}\z/, headers["X-Request-ID"])
    refute headers.key?("Content-Type")
    assert_nil http.last.body
  end

  def test_post_sends_json
    http = FakeHttp.new.ok(session_data, status: 201)
    client(http).payment_sessions.create(amount: "49.00", currency: "USD", metadata: { order_id: "1042" })
    assert_equal "POST", http.last.http_method
    assert_equal "application/json", http.last.headers["Content-Type"]
    assert_equal({ "amount" => "49.00", "currency" => "USD", "metadata" => { "order_id" => "1042" } }, http.last_json)
  end

  def test_response_info
    http = FakeHttp.new.ok(session_data, status: 201, request_id: "req_abc12345")
    session = client(http).payment_sessions.create(amount: "49.00", currency: "USD")
    assert_equal 201, session.last_response.http_status
    assert_equal "req_abc12345", session.last_response.request_id
    assert_equal "test", session.last_response.mode
    refute session.last_response.replay?

    http.ok(session_data, status: 200)
    assert client(http).payment_sessions.create(amount: "49.00", currency: "USD").last_response.replay?
  end

  def test_error_classes
    cases = {
      [401, "AUTHENTICATION_FAILED"] => Kemypay::AuthenticationError,
      [403, "IP_NOT_ALLOWED"] => Kemypay::PermissionError,
      [404, "RESOURCE_NOT_FOUND"] => Kemypay::NotFoundError,
      [409, "IDEMPOTENCY_CONFLICT"] => Kemypay::IdempotencyError,
      [409, "PAYMENT_SESSION_CLOSED"] => Kemypay::InvalidRequestError,
      [422, "VALIDATION_ERROR"] => Kemypay::InvalidRequestError,
      [400, "BAD_REQUEST"] => Kemypay::InvalidRequestError,
      [429, "RATE_LIMIT_EXCEEDED"] => Kemypay::RateLimitError,
      [500, "INTERNAL_ERROR"] => Kemypay::APIError
    }
    cases.each do |(status, code), klass|
      http = FakeHttp.new.error(status, code, "Nope.", details: { "status" => "x" })
      error = assert_raises(klass) { client(http, max_retries: 0).payment_sessions.cancel(SESSION_ID) }
      assert_instance_of klass, error
      assert_equal code, error.code
      assert_equal status, error.http_status
      assert_equal "req_server_err1", error.request_id
      assert_equal({ "status" => "x" }, error.details)
      assert_kind_of Kemypay::Error, error
    end
  end

  def test_field_errors_and_retry_after
    http = FakeHttp.new.error(422, "VALIDATION_ERROR", "Invalid.",
                              details: { "amount" => "Must be a string.", "n" => 1 })
    error = assert_raises(Kemypay::InvalidRequestError) { client(http).payment_sessions.create(amount: "1", currency: "USD") }
    assert_equal({ "amount" => "Must be a string." }, error.field_errors)

    http = FakeHttp.new.error(429, "RATE_LIMIT_EXCEEDED", details: { "retry_after" => "7" })
    error = assert_raises(Kemypay::RateLimitError) { client(http).payment_sessions.create(amount: "1", currency: "USD") }
    assert_equal 7, error.retry_after
    assert_equal({}, error.field_errors)
  end

  def test_unexpected_answer_and_request_id_fallbacks
    http = FakeHttp.new.answer(502, "<html>Bad gateway</html>", headers: { "x-request-id" => "edge-req-1" })
    error = assert_raises(Kemypay::APIError) { client(http, max_retries: 0).payment_sessions.retrieve(SESSION_ID) }
    assert_equal "API_ERROR", error.code
    assert_equal 502, error.http_status
    assert_equal "edge-req-1", error.request_id

    http = FakeHttp.new.answer(500, "")
    error = assert_raises(Kemypay::APIError) { client(http, max_retries: 0).payment_sessions.retrieve(SESSION_ID) }
    assert_equal http.last.headers["X-Request-ID"], error.request_id
  end

  def test_success_false_is_an_error
    http = FakeHttp.new.answer(200,
                               { "success" => false, "error" => { "code" => "OPERATION_FAILED", "message" => "x" } })
    error = assert_raises(Kemypay::APIError) { client(http).payment_sessions.create(amount: "1", currency: "USD") }
    assert_equal "OPERATION_FAILED", error.code
  end

  def test_keys_are_masked_in_error_messages
    http = FakeHttp.new.error(401, "AUTHENTICATION_FAILED", "Unknown key sk_live_fake_leak123 and whsec_fake_leak456.")
    error = assert_raises(Kemypay::AuthenticationError) { client(http).payment_sessions.retrieve(SESSION_ID) }
    refute_includes error.message, "leak"
    assert_includes error.message, "sk_live_***"
    assert_includes error.message, "whsec_***"
  end

  def test_get_is_retried_on_5xx_with_growing_wait_and_new_request_id
    http = FakeHttp.new.error(503, "SERVICE_UNAVAILABLE").error(500, "INTERNAL_ERROR").ok(session_data)
    kemypay = client(http)
    session = kemypay.payment_sessions.retrieve(SESSION_ID)
    assert_equal SESSION_ID, session.id
    assert_equal 3, http.requests.size
    assert_equal [0.5, 1.0], @sleeps
    ids = http.requests.map { |r| r.headers["X-Request-ID"] }
    assert_equal 3, ids.uniq.size, "a new X-Request-ID on every attempt"
  end

  def test_own_request_id_is_kept_on_every_attempt
    http = FakeHttp.new.error(503, "SERVICE_UNAVAILABLE").ok(session_data)
    client(http).payment_sessions.retrieve(SESSION_ID, request_id: "checkout-1042-a")
    assert_equal(["checkout-1042-a"] * 2, http.requests.map { |r| r.headers["X-Request-ID"] })
    assert_raises(Kemypay::InvalidArgumentError) { client.payment_sessions.retrieve(SESSION_ID, request_id: "bad id") }
  end

  def test_get_gives_up_after_max_retries
    http = FakeHttp.new
    3.times { http.error(500, "INTERNAL_ERROR") }
    assert_raises(Kemypay::APIError) { client(http).payment_sessions.retrieve(SESSION_ID) }
    assert_equal 3, http.requests.size
  end

  def test_get_is_retried_after_a_network_error_and_a_timeout
    http = FakeHttp.new
                   .answer(raise_error: Kemypay::NetworkError.new("connection refused"))
                   .answer(raise_error: Kemypay::NetworkError.new("slow", timeout: true))
                   .ok([])
    assert_equal [], client(http).crypto_assets.list
    assert_equal 3, http.requests.size
  end

  def test_429_waits_retry_after_unless_too_long
    http = FakeHttp.new.error(429, "RATE_LIMIT_EXCEEDED", details: { "retry_after" => 3 }).ok([])
    client(http).crypto_assets.list
    assert_equal [3], @sleeps

    http = FakeHttp.new.error(429, "RATE_LIMIT_EXCEEDED", details: { "retry_after" => 60 })
    assert_raises(Kemypay::RateLimitError) { client(http).crypto_assets.list }
    assert_equal 1, http.requests.size
  end

  def test_wait_is_capped_by_max_retry_delay
    http = FakeHttp.new
    4.times { http.error(500, "INTERNAL_ERROR") }
    http.ok([])
    client(http, max_retries: 4, max_retry_delay: 1.5).crypto_assets.list
    assert_equal [0.5, 1.0, 1.5, 1.5], @sleeps
  end

  def test_post_is_never_retried
    http = FakeHttp.new.error(503, "SERVICE_UNAVAILABLE")
    assert_raises(Kemypay::APIError) { client(http).payment_sessions.create(amount: "1.00", currency: "USD") }
    assert_equal 1, http.requests.size

    http = FakeHttp.new.answer(raise_error: Kemypay::NetworkError.new("reset"))
    error = assert_raises(Kemypay::APIConnectionError) do
      client(http).payment_sessions.create(amount: "1.00", currency: "USD", reference: "order-1")
    end
    assert_equal 1, http.requests.size
    assert_equal "NETWORK_ERROR", error.code
    assert_equal 0, error.http_status
    assert_match(/same reference/, error.message)
    assert_equal http.last.headers["X-Request-ID"], error.request_id
  end

  def test_timeout_code
    http = FakeHttp.new.answer(raise_error: Kemypay::NetworkError.new("read", timeout: true))
    error = assert_raises(Kemypay::APIConnectionError) { client(http).crypto_payments.cancel("abc") }
    assert_equal "TIMEOUT", error.code
  end

  def test_4xx_is_not_retried
    http = FakeHttp.new.error(404, "RESOURCE_NOT_FOUND")
    assert_raises(Kemypay::NotFoundError) { client(http).payment_sessions.retrieve(SESSION_ID) }
    assert_equal 1, http.requests.size
  end
end
