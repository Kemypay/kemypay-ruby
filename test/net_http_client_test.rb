# frozen_string_literal: true

require_relative "test_helper"
require "socket"

# The built-in client against a tiny local HTTP server (127.0.0.1 only, no outside network).
class NetHttpClientTest < Minitest::Test
  include KemypayTestHelpers

  def serve(response, delay: 0)
    server = TCPServer.new("127.0.0.1", 0)
    received = Queue.new
    thread = Thread.new do
      socket = server.accept
      head = +""
      head << socket.gets until head.end_with?("\r\n\r\n")
      length = head[/content-length: (\d+)/i, 1].to_i
      received << (head + (length.positive? ? socket.read(length) : ""))
      sleep delay
      socket.write(response)
      socket.close
    rescue IOError, Errno::EPIPE, Errno::ECONNRESET
      nil
    end
    yield "http://127.0.0.1:#{server.addr[1]}/v1", received
  ensure
    thread&.kill
    server&.close
  end

  def http_response(status, body, extra = "")
    "HTTP/1.1 #{status}\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n" \
      "X-Request-ID: srv-req-0001\r\n#{extra}Connection: close\r\n\r\n#{body}"
  end

  def test_sends_the_request_and_reads_the_answer
    body = JSON.generate({ "success" => true, "data" => session_data, "meta" => { "request_id" => "req_srv_1" } })
    serve(http_response("201 Created", body)) do |base, received|
      kemypay = Kemypay::Client.new(SECRET, api_base: base)
      session = kemypay.payment_sessions.create(amount: "49.00", currency: "USD", reference: "order-1042")
      assert_equal "49.00", session.amount
      assert_equal "req_srv_1", session.last_response.request_id
      raw = received.pop
      assert_match(%r{\APOST /v1/payment-sessions HTTP/1.1}, raw)
      assert_match(/^Authorization: Bearer #{SECRET}\r$/i, raw)
      assert_match(%r{^User-Agent: KemyPay-SDK/ruby/}i, raw)
      assert_match(/^X-Kemypay-Client: kemypay-ruby/i, raw)
      assert_match(/^Content-Type: application\/json\r$/i, raw)
      assert raw.end_with?('{"amount":"49.00","currency":"USD","reference":"order-1042"}')
    end
  end

  def test_never_follows_a_redirect
    serve(http_response("302 Found", "", "Location: https://elsewhere.example/\r\n")) do |base, _|
      kemypay = Kemypay::Client.new(SECRET, api_base: base, max_retries: 0)
      error = assert_raises(Kemypay::APIError) { kemypay.payment_sessions.retrieve(SESSION_ID) }
      assert_equal 302, error.http_status
      assert_equal "srv-req-0001", error.request_id
    end
  end

  def test_timeout
    serve(http_response("200 OK", "{}"), delay: 2) do |base, _|
      kemypay = Kemypay::Client.new(SECRET, api_base: base, timeout: 0.3, max_retries: 0)
      error = assert_raises(Kemypay::APIConnectionError) { kemypay.payment_sessions.retrieve(SESSION_ID) }
      assert_equal "TIMEOUT", error.code
    end
  end

  def test_connection_refused
    port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
    kemypay = Kemypay::Client.new(SECRET, api_base: "http://127.0.0.1:#{port}/v1", max_retries: 0)
    error = assert_raises(Kemypay::APIConnectionError) { kemypay.crypto_assets.list }
    assert_equal "NETWORK_ERROR", error.code
  end
end
