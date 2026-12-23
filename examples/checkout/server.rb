# frozen_string_literal: true

# KemyPay checkout example: a tiny shop in plain Ruby (WEBrick, no framework), using the kemypay gem on the server and
# kemypay.js in the browser. Run it with:
#
#     bundle install
#     bundle exec ruby server.rb
#
#   POST /api/checkout       creates a payment session with your SECRET key (server side only).
#                            Optional JSON body: { "currency": "USD" | "XAF", "methods": ["crypto"] | ["mobile_money"] }
#   GET  /api/config         the PUBLISHABLE key and the product, for the page
#   GET  /api/orders/{ref}   order status, confirmed by the webhook and by the API (never by the browser)
#   POST /webhooks/kemypay   receives and verifies KemyPay webhooks
#   GET  /                   the payment page (public/), which uses kemypay.js with your publishable key

require "kemypay"
require "webrick"
require "securerandom"
require_relative "order_store"

# ── Configuration ──

# Reads KEY=VALUE lines of the example's .env file into ENV (real environment variables win).
def load_dot_env(file)
  return unless File.readable?(file)

  File.foreach(file) do |line|
    line = line.strip
    next if line.empty? || line.start_with?("#") || !line.include?("=")

    name, value = line.split("=", 2).map(&:strip)
    ENV[name] ||= value.sub(/\s+#.*\z/, "").delete_prefix('"').delete_suffix('"')
  end
end

load_dot_env(File.join(__dir__, ".env"))

SECRET_KEY = ENV.fetch("KEMYPAY_SECRET_KEY", "")
PUBLISHABLE_KEY = ENV.fetch("KEMYPAY_PUBLISHABLE_KEY", "")
WEBHOOK_SECRET = ENV.fetch("KEMYPAY_WEBHOOK_SECRET", "")
API_BASE = ENV.fetch("KEMYPAY_API_BASE", Kemypay::Client::DEFAULT_API_BASE)
PORT = Integer(ENV.fetch("PORT", "4242"))
BIND = ENV.fetch("BIND", "127.0.0.1") # "0.0.0.0" inside a container
BASE_URL = ENV.fetch("BASE_URL", "http://localhost:#{PORT}").chomp("/")

# What this demo shop sells. The amount is always a string, in the currency's unit.
# THE PRICE IS SET HERE, ON THE SERVER: the browser only picks the currency, never the amount.
PRODUCT = { "name" => "Premium T-shirt", "amount" => "9.00", "currency" => "USD" }.freeze
PRICES = { "USD" => "9.00", "XAF" => "5000" }.freeze # both currencies offer crypto (worldwide) AND mobile money

# Payment methods: by default a session offers crypto AND mobile money. Your code decides per session:
# leave `methods` out for both, or send ["crypto"] or ["mobile_money"] to offer only one.
METHODS = %w[crypto mobile_money].freeze

ORDERS = OrderStore.new(File.join(__dir__, "var"))

# One client for the whole app: create it once, reuse it (thread-safe).
def kemypay
  @kemypay ||= begin
    unless SECRET_KEY.start_with?("sk_test_")
      raise Kemypay::InvalidArgumentError,
            "Set KEMYPAY_SECRET_KEY to your TEST secret key (sk_test_…) in .env. This example never uses live keys."
    end

    Kemypay::Client.new(SECRET_KEY, api_base: API_BASE)
  end
end

# ── Checkout ──

# Creates the payment session. Only the shopper's choices (currency, methods) come from the browser, never an amount.
def create_checkout(input)
  currency = input.fetch("currency", PRODUCT["currency"])
  raise Kemypay::InvalidArgumentError, "Unknown currency. Use one of: #{PRICES.keys.join(", ")}." unless PRICES.key?(currency)

  methods = check_methods(input["methods"])
  reference = "order-#{Time.now.utc.strftime("%Y%m%d%H%M%S")}-#{SecureRandom.hex(3)}"
  params = {
    amount: PRICES[currency], # a string, from the server
    currency: currency,
    description: PRODUCT["name"],
    reference: reference, # makes the call idempotent: a retry with the same body returns the same session
    return_url: "#{BASE_URL}/thanks.html?order=#{reference}",
    cancel_url: "#{BASE_URL}/",
    metadata: { product: PRODUCT["name"] }
  }
  params[:methods] = methods if methods # no `methods` = crypto AND mobile money (the default)
  session = kemypay.payment_sessions.create(params)

  ORDERS.save(reference,
              { "reference" => reference, "session_id" => session.id, "status" => "pending", "paid_at" => nil })

  # Only the client_secret and the hosted page url go to the browser. Never the secret key.
  { order: reference, client_secret: session.client_secret, url: session.url, expires_at: session.expires_at }
end

# `methods` sent by the page: nil (both, the default) or a list of allowed methods without duplicates.
def check_methods(methods)
  return nil if methods.nil?

  valid = methods.is_a?(Array) && !methods.empty? && methods.uniq.size == methods.size &&
          methods.all? { |m| METHODS.include?(m) }
  unless valid
    raise Kemypay::InvalidArgumentError,
          '`methods` must be ["crypto"], ["mobile_money"] or ["crypto", "mobile_money"], or be left out.'
  end

  methods
end

def order_status(reference)
  order = ORDERS.find(reference)
  return nil unless order

  if order["status"] == "pending"
    # The webhook is the main signal; reading the session with the secret key is the safety net.
    session = kemypay.payment_sessions.retrieve(order["session_id"])
    if session.completed?
      order = fulfil(order, "api")
    elsif [Kemypay::PaymentSession::STATUS_EXPIRED, Kemypay::PaymentSession::STATUS_CANCELLED].include?(session.status)
      order["status"] = session.status
      ORDERS.save(reference, order)
    end
  end

  { order: order["reference"], status: order["status"], paid_at: order["paid_at"] }
end

def fulfil(order, source)
  return order if order["status"] == "paid" # already done: never ship twice

  order = order.merge("status" => "paid", "paid_at" => Time.now.utc.iso8601)
  ORDERS.save(order["reference"], order)
  warn "Order #{order["reference"]} paid (confirmed by #{source}). Ship it!"
  order
end

# ── Webhooks ──

def handle_webhook(raw_body, signature)
  return [400, { error: "Webhook secret not configured" }] if WEBHOOK_SECRET.empty?

  begin
    # One line: checks the signature on the RAW body and the age of the delivery (5 minutes), then decodes it.
    event = Kemypay::Webhook.construct_event(raw_body, signature, WEBHOOK_SECRET)
  rescue Kemypay::SignatureVerificationError, Kemypay::UnexpectedValueError => e
    warn "Webhook refused: #{e.message}"
    return [400, { error: "Invalid signature" }]
  end

  process_event(event) if ORDERS.mark_event_processed(event.id) # else: duplicate delivery, already processed
  [200, { received: true }] # answer 2xx fast, or KemyPay retries
end

def process_event(event)
  session = event.payment_session
  return unless session # this shop only listens to payment_session.* events

  order = session.reference && ORDERS.find(session.reference)
  warn "Webhook #{event.type} (#{event.mode}) for #{session.reference || "unknown order"}"

  case event.type
  when "payment_session.completed"
    # Crypto: `paid` / `paid_over` = the full amount arrived. `wrong_amount` (less than asked) and `paid_late` also
    # complete the session (the money is on your balance): decide yourself, here we only flag it.
    if session.payment && !session.payment.fully_paid?
      warn "Order #{session.reference}: crypto payment #{session.payment.crypto_status}. Check the amount before shipping."
    end
    fulfil(order, "webhook") if order
  when "payment_session.expired", "payment_session.cancelled"
    if order && order["status"] == "pending"
      ORDERS.save(order["reference"], order.merge("status" => event.type.delete_prefix("payment_session.")))
    end
  when "payment_session.payment_failed"
    nil # a mobile money attempt failed: the session stays open, the customer can try again
  end
end

# ── Tiny HTTP plumbing ──

def send_json(res, status, body)
  res.status = status
  res["Content-Type"] = "application/json"
  res["Cache-Control"] = "no-store"
  res.body = JSON.generate(body)
end

def api_route(res)
  status, body = yield
  send_json(res, status, body)
rescue Kemypay::APIError => e
  # Every API error has a stable code, a message and a request id (quote it to support). Never a key.
  warn "KemyPay error #{e.code} (HTTP #{e.http_status}, request #{e.request_id || "-"}): #{e.message}"
  send_json(res, e.http_status.between?(400, 499) ? 400 : 502, { error: e.message, code: e.code })
rescue Kemypay::InvalidArgumentError, JSON::ParserError => e
  send_json(res, 400, { error: e.message })
end

server = WEBrick::HTTPServer.new(
  Port: PORT, BindAddress: BIND, DocumentRoot: File.join(__dir__, "public"),
  AccessLog: [], Logger: WEBrick::Log.new($stderr, WEBrick::Log::WARN)
)

server.mount_proc("/api/checkout") do |req, res|
  next send_json(res, 405, { error: "Use POST" }) unless req.request_method == "POST"

  api_route(res) do
    input = req.body.to_s.empty? ? {} : JSON.parse(req.body)
    [200, create_checkout(input.is_a?(Hash) ? input : {})]
  end
end

server.mount_proc("/api/config") do |_req, res|
  api_route(res) do
    # The publishable key is public by design: it only works from your allowed domains.
    # PublishableKey.check refuses a secret key here, so it can never reach the browser by mistake.
    [200, { publishableKey: Kemypay::PublishableKey.check(PUBLISHABLE_KEY), apiBase: API_BASE,
            product: PRODUCT, prices: PRICES }]
  end
end

server.mount_proc("/api/orders/") do |req, res|
  api_route(res) do
    status = order_status(WEBrick::HTTPUtils.unescape(req.path.delete_prefix("/api/orders/")))
    status ? [200, status] : [404, { error: "Unknown order" }]
  end
end

server.mount_proc("/webhooks/kemypay") do |req, res|
  next send_json(res, 405, { error: "Use POST" }) unless req.request_method == "POST"

  # The RAW body, exactly as received: never a re-encoded JSON.
  status, body = handle_webhook(req.body.to_s, req[Kemypay::Webhook::SIGNATURE_HEADER])
  send_json(res, status, body)
end

trap("INT") { server.shutdown }
trap("TERM") { server.shutdown }
warn "Acme Shop (KemyPay example) on #{BASE_URL}"
server.start
