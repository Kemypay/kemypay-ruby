# frozen_string_literal: true

require_relative "test_helper"

class ClientTest < Minitest::Test
  include KemypayTestHelpers

  def test_test_and_live_keys_set_the_mode
    assert_equal "test", Kemypay::Client.new("sk_test_fake_abc").mode
    live = Kemypay::Client.new("  sk_live_fake_abc  ")
    assert_equal "live", live.mode
    assert live.live?
  end

  def test_refuses_a_publishable_key
    error = assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new("pk_test_fake_abc") }
    assert_match(/publishable key/, error.message)
    refute_includes error.message, "pk_test_fake_abc"
  end

  def test_refuses_an_empty_or_unknown_key
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new("") }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(nil) }
    error = assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new("rk_test_fake_abc") }
    assert_match(/sk_test_ or sk_live_/, error.message)
  end

  def test_https_only_except_localhost
    assert_equal "https://api.kemypay.com/v1", Kemypay::Client.new(SECRET).api_base
    assert_equal "http://localhost:4343/v1", Kemypay::Client.new(SECRET, api_base: "http://localhost:4343/v1/").api_base
    assert_equal "http://127.0.0.1:9/v1", Kemypay::Client.new(SECRET, api_base: "http://127.0.0.1:9/v1").api_base
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, api_base: "http://api.example/v1") }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, api_base: "not a url") }
  end

  def test_unknown_options_and_bad_values_are_refused
    error = assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, retries: 3) }
    assert_match(/Unknown option/, error.message)
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, max_retries: 11) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, max_retries: -1) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, max_retry_delay: -1) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, timeout: 0) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Client.new(SECRET, http_client: Object.new) }
  end

  def test_inspect_never_shows_the_key
    kemypay = client
    [kemypay.inspect, kemypay.to_s, kemypay.payment_sessions.inspect].each do |text|
      refute_includes text, SECRET
    end
  end

  def test_services_are_exposed
    kemypay = client
    assert_kind_of Kemypay::PaymentSessionService, kemypay.payment_sessions
    assert_kind_of Kemypay::CryptoAssetService, kemypay.crypto_assets
    assert_kind_of Kemypay::CryptoPaymentService, kemypay.crypto_payments
    assert_kind_of Kemypay::MobileMoneyCollectionService, kemypay.mobile_money_collections
    assert_kind_of Kemypay::MobileMoneyPaymentLinkService, kemypay.mobile_money_payment_links
    assert kemypay.frozen?
  end
end
