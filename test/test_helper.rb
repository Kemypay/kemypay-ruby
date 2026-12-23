# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "kemypay"
require "minitest/autorun"

# A fake HTTP client: records every request and answers from a queue. No network, no real key.
class FakeHttp
  attr_reader :requests

  def initialize
    @requests = []
    @answers = []
  end

  # Queues an answer: a Hash (JSON envelope), a raw String, or an exception to raise.
  def answer(status = 200, body = nil, headers: {}, raise_error: nil)
    @answers << [status, body, headers, raise_error]
    self
  end

  def ok(data, status: 200, pagination: nil, request_id: "req_server_0001", mode: "test")
    envelope = { "success" => true, "data" => data, "meta" => { "request_id" => request_id, "mode" => mode } }
    envelope["pagination"] = pagination if pagination
    answer(status, envelope)
  end

  def error(status, code, message = "Refused.", details: nil, request_id: "req_server_err1")
    err = { "code" => code, "message" => message }
    err["details"] = details if details
    answer(status, { "success" => false, "error" => err, "meta" => { "request_id" => request_id } })
  end

  def call(request)
    @requests << request
    raise "FakeHttp: no answer queued for #{request.http_method} #{request.url}" if @answers.empty?

    status, body, headers, error = @answers.shift
    raise error if error

    raw = body.is_a?(String) ? body : JSON.generate(body)
    Kemypay::HttpResponse.new(status: status, headers: headers, body: raw)
  end

  def last
    @requests.last
  end

  def last_json
    JSON.parse(last.body)
  end
end

module KemypayTestHelpers
  SECRET = "sk_test_fake_0123456789"
  WHSEC = "whsec_fake_0123456789"
  SESSION_ID = "6f1c0c3e-8f0a-4a57-9a0e-1f4c3b2a9d10"

  def client(http = FakeHttp.new, **options)
    @sleeps = []
    Kemypay::Client.new(SECRET, http_client: http, sleep: ->(s) { @sleeps << s }, **options)
  end

  def session_data(overrides = {})
    {
      "id" => SESSION_ID, "object" => "payment_session", "status" => "open", "amount" => "49.00",
      "currency" => "USD", "description" => "Acme Pro, 1 year", "methods" => %w[crypto mobile_money],
      "service_code" => nil, "reference" => "order-1042", "customer_email" => nil,
      "metadata" => { "order_id" => "1042" }, "return_url" => "https://acmeshop.example/thanks",
      "cancel_url" => "https://acmeshop.example/cart",
      "client_secret" => "#{SESSION_ID}_secret_1766398800_#{"x" * 43}",
      "url" => "https://kemypay.com/pay/session/#{SESSION_ID}?t=abc", "payment" => nil, "mode" => "test",
      "created_at" => "2026-12-22T10:05:00+00:00", "expires_at" => "2026-12-22T10:20:00+00:00",
      "completed_at" => nil, "cancelled_at" => nil, "expired_at" => nil
    }.merge(overrides)
  end

  def crypto_payment_data(overrides = {})
    {
      "id" => "0f0e8c8a-1b2c-4d3e-9f40-5a6b7c8d9e0f", "order_id" => "order-2026-12-20-0001", "service_code" => nil,
      "link_id" => nil, "status" => "created", "is_final" => false, "currency" => "USDT", "network" => "TRON",
      "address" => "TQx8sV3mKp2nR7wYc4bJ6dF9eH1gL5aZt", "memo" => nil, "amount" => "25.000000",
      "network_fee" => "1.000000", "amount_to_pay" => "26.000000", "amount_received" => "0.000000",
      "fee" => "0.000000", "network_fee_charged" => "0.000000", "underpaid_tolerance_percent" => "0.5",
      "expires_at" => "2026-12-20T11:00:00+00:00", "paid_at" => nil, "created_at" => "2026-12-20T10:30:00+00:00",
      "checkout_url" => "https://kemypay.com/pay/crypto/0f0e8c8a-1b2c-4d3e-9f40-5a6b7c8d9e0f"
    }.merge(overrides)
  end

  def collection_data(overrides = {})
    {
      "code" => "MMC-7Q2X-9KD4", "reference" => "order-2026-10-29-0001", "service_code" => "svc_1",
      "status" => "processing", "country" => "CMR", "operator" => "MTN_CMR", "phone_number" => "237670000789",
      "currency" => "XAF", "value" => "1000", "amount" => "1000", "fee" => "0", "fee_bearer" => "merchant",
      "net_amount" => "1000", "description" => nil, "metadata" => {}, "created_at" => "2026-10-29T10:00:00+00:00",
      "completed_at" => nil
    }.merge(overrides)
  end
end
