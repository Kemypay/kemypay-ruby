# frozen_string_literal: true

require_relative "test_helper"

class ServicesTest < Minitest::Test
  include KemypayTestHelpers

  BASE = "https://api.kemypay.com/v1"

  def test_payment_sessions
    http = FakeHttp.new
    kemypay = client(http)

    http.ok(session_data, status: 201)
    session = kemypay.payment_sessions.create({ amount: "49.00", currency: "USD", methods: [:crypto] })
    assert_equal ["POST", "#{BASE}/payment-sessions"], [http.last.http_method, http.last.url]
    assert_equal ["crypto"], http.last_json["methods"]
    assert_equal "49.00", session.amount
    assert_equal %w[crypto mobile_money], session.payment_methods
    assert session.open?
    refute session.live?

    http.ok(session_data("status" => "completed",
                         "payment" => { "method" => "crypto",
                                        "crypto_status" => "paid_over" }))
    session = kemypay.payment_sessions.retrieve(" #{SESSION_ID} ")
    assert_equal "#{BASE}/payment-sessions/#{SESSION_ID}", http.last.url
    assert session.completed?
    assert session.payment.fully_paid?

    http.ok(session_data("status" => "cancelled", "client_secret" => nil, "url" => nil))
    session = kemypay.payment_sessions.cancel(SESSION_ID)
    assert_equal "#{BASE}/payment-sessions/#{SESSION_ID}/cancel", http.last.url
    assert_nil session.client_secret

    http.ok([session_data], pagination: { "page" => 1, "limit" => 50, "total" => 51, "pages" => 2 })
    page = kemypay.payment_sessions.list(status: "completed", limit: 50, page: 1)
    assert_equal "#{BASE}/payment-sessions?status=completed&limit=50&page=1", http.last.url
    assert_equal 1, page.size
    assert_equal 51, page.total
    assert page.more?
    assert_equal 2, page.next_page
    assert_kind_of Kemypay::PaymentSession, page.first
  end

  def test_fully_paid_rules
    paid = ->(payment) { Kemypay::PaymentSession.construct_from(session_data("payment" => payment)).payment.fully_paid? }
    assert paid.call({ "method" => "mobile_money", "mobile_money_payment" => "MMC-1" })
    assert paid.call({ "method" => "crypto", "crypto_status" => "paid" })
    refute paid.call({ "method" => "crypto", "crypto_status" => "wrong_amount" })
    refute paid.call({ "method" => "crypto", "crypto_status" => "paid_late" })
  end

  def test_amounts_must_be_strings
    kemypay = client
    error = assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.create(amount: 49.0, currency: "USD") }
    assert_match(/decimal string/, error.message)
    assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.create(amount: 49, currency: "USD") }
    assert_raises(Kemypay::InvalidArgumentError) do
      kemypay.crypto_payments.create(amount: "25", currency: "USDT", network: "TRON", order_id: "o",
                                     underpaid_tolerance_percent: 0.5)
    end
    error = assert_raises(Kemypay::InvalidArgumentError) do
      kemypay.payment_sessions.create(amount: "1.00", currency: "USD", metadata: { "x" => 1.5 })
    end
    assert_match(/metadata\.x/, error.message)
    assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.create(amount: Rational(1, 2), currency: "USD") }
    assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.create("not a hash") }
  end

  def test_ids_are_required_and_encoded
    http = FakeHttp.new.ok(collection_data)
    kemypay = client(http)
    assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.retrieve("") }
    assert_raises(Kemypay::InvalidArgumentError) { kemypay.payment_sessions.retrieve(nil) }
    kemypay.mobile_money_collections.retrieve("a/b c?d")
    assert_equal "#{BASE}/mobile-money/collections/a%2Fb%20c%3Fd", http.last.url
  end

  def test_crypto_assets
    http = FakeHttp.new.ok([{ "currency" => "USDT", "network" => "TRON", "name" => "Tether USD (TRC-20)",
                              "decimals" => 6, "available" => true, "testnet" => "nile" }])
    assets = client(http).crypto_assets.list
    assert_equal "#{BASE}/crypto/assets", http.last.url
    assert_equal "USDT:TRON", assets.first.pair
    assert_equal 6, assets.first.decimals
    assert assets.first.available
    assert_equal "nile", assets.first.testnet
  end

  def test_crypto_payments
    http = FakeHttp.new
    kemypay = client(http)

    http.ok(crypto_payment_data, status: 201)
    payment = kemypay.crypto_payments.create(amount: "25.00", currency: "USDT", network: "TRON",
                                             order_id: "order-2026-12-20-0001", expires_in_minutes: 30,
                                             underpaid_tolerance_percent: "0.5")
    assert_equal "#{BASE}/crypto/payments", http.last.url
    assert_equal 30, http.last_json["expires_in_minutes"]
    assert_equal "26.000000", payment.amount_to_pay
    assert_nil payment.transfers
    refute payment.paid?

    http.ok(crypto_payment_data(
              "status" => "paid", "is_final" => true,
              "transfers" => [{ "txid" => "abc", "amount" => "26.000000", "from" => "TXyz", "block" => 73_378_782,
                                "status" => "confirmed", "at" => "2026-12-20T10:41:00+00:00" }],
              "history" => [{ "from" => nil, "to" => "created", "at" => "2026-12-20T10:30:00+00:00" }]
            ))
    payment = kemypay.crypto_payments.retrieve(payment.id)
    assert payment.paid?
    assert payment.final?
    assert_equal 73_378_782, payment.transfers.first.block
    assert payment.transfers.first.counted
    assert_equal "created", payment.history.first.to

    http.ok(crypto_payment_data("status" => "cancelled"))
    kemypay.crypto_payments.cancel(payment.id)
    assert_equal "#{BASE}/crypto/payments/#{payment.id}/cancel", http.last.url
  end

  def test_crypto_payments_cursor_pages
    http = FakeHttp.new
    http.ok([crypto_payment_data("id" => "p1")], pagination: { "next_cursor" => "c2", "limit" => 1 })
    http.ok([crypto_payment_data("id" => "p2")], pagination: { "next_cursor" => nil, "limit" => 1 })
    kemypay = client(http)
    ids = kemypay.crypto_payments.each_payment(status: "paid", limit: 1).map(&:id)
    assert_equal %w[p1 p2], ids
    assert_equal "#{BASE}/crypto/payments?status=paid&limit=1", http.requests[0].url
    assert_equal "#{BASE}/crypto/payments?status=paid&limit=1&cursor=c2", http.requests[1].url

    http.ok([], pagination: { "next_cursor" => "" })
    page = kemypay.crypto_payments.list(cursor: "c9")
    refute page.more?
    assert_nil page.next_cursor
  end

  def test_mobile_money_collections
    http = FakeHttp.new
    kemypay = client(http)

    http.ok(collection_data, status: 201)
    collection = kemypay.mobile_money_collections.create(
      service: "019a8f2e-4c1b-7d3a-9e55-2b6f0c1d8a47", amount: "1000", currency: "XAF",
      phone_number: "237670000789", reference: "order-2026-10-29-0001"
    )
    assert_equal "#{BASE}/mobile-money/collections", http.last.url
    assert_equal "processing", collection.status
    refute collection.completed?

    http.ok(collection_data("status" => "completed"))
    assert kemypay.mobile_money_collections.retrieve(collection.code).completed?

    http.ok([collection_data("status" => "failed")],
            pagination: { "page" => 1, "pages" => 1, "total" => 1, "limit" => 20 })
    page = kemypay.mobile_money_collections.list(status: "failed", service: nil)
    assert_equal "#{BASE}/mobile-money/collections?status=failed", http.last.url
    assert page.first.failed?
    refute page.more?
  end

  def test_mobile_money_payment_links
    http = FakeHttp.new
    kemypay = client(http)
    link_data = {
      "code" => "PL-1", "url" => "https://kemypay.com/l/PL-1", "service_code" => "svc", "status" => "active",
      "amount" => "5000", "currency" => "XAF", "description" => "Order 1042", "fee_bearer" => "merchant",
      "notify_customer" => false, "metadata" => {}, "attempts" => 0, "payment" => nil,
      "created_at" => "2026-12-22T10:00:00+00:00", "expires_at" => "2026-12-23T10:00:00+00:00"
    }

    http.ok(link_data, status: 201)
    link = kemypay.mobile_money_payment_links.create(service: "svc", amount: "5000", currency: "XAF",
                                                     description: "Order 1042", notify_customer: false)
    assert_equal false, http.last_json["notify_customer"]
    assert link.active?

    http.ok(link_data.merge("status" => "paid", "payment" => collection_data("status" => "completed")))
    link = kemypay.mobile_money_payment_links.retrieve("PL-1")
    assert link.payment.completed?

    http.ok(link_data.merge("status" => "disabled"))
    kemypay.mobile_money_payment_links.disable("PL-1")
    assert_equal "#{BASE}/mobile-money/payment-links/PL-1/disable", http.last.url

    http.ok([link_data], pagination: { "page" => 2, "pages" => 2, "total" => 21, "limit" => 20 })
    page = kemypay.mobile_money_payment_links.list(page: 2)
    assert_equal "#{BASE}/mobile-money/payment-links?page=2", http.last.url
    assert_nil page.next_page
  end
end
