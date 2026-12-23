# frozen_string_literal: true

require_relative "test_helper"

class WebhookTest < Minitest::Test
  include KemypayTestHelpers

  NOW = 1_766_401_200

  def payload(type = "payment_session.completed", data = session_data("status" => "completed"))
    JSON.generate({ "id" => "evt_01", "type" => type, "created_at" => "2026-12-22T10:20:00+00:00", "mode" => "test",
                    "data" => data })
  end

  def header(body, secret: WHSEC, timestamp: NOW)
    Kemypay::Webhook.generate_test_header(body, secret, timestamp: timestamp)
  end

  def test_known_vector
    # Computed independently (Python hmac): HMAC-SHA256("whsec_fake_vector", "1766401200.<body>")
    body = '{"id":"evt_1","type":"payment_session.completed"}'
    assert_equal "b78cc8629ad13712e4a622aa84b6416cdaca9e0dc9663cb17bfbeba544000111",
                 Kemypay::Webhook.compute_signature(NOW, body, "whsec_fake_vector")
    header = "t=#{NOW},v1=b78cc8629ad13712e4a622aa84b6416cdaca9e0dc9663cb17bfbeba544000111"
    assert Kemypay::Webhook.verify_signature(body, header, "whsec_fake_vector", now: NOW)
  end

  def test_construct_event
    body = payload
    event = Kemypay::Webhook.construct_event(body, header(body), WHSEC, now: NOW + 10)
    assert_equal "evt_01", event.id
    assert_equal "payment_session.completed", event.type
    refute event.live?
    assert_equal SESSION_ID, event.payment_session.id
    assert_nil event.crypto_payment
    assert_nil event.mobile_money_collection
  end

  def test_typed_objects_by_event_family
    body = payload("crypto.payment.paid", crypto_payment_data("status" => "paid"))
    assert Kemypay::Webhook.construct_event(body, header(body), WHSEC, now: NOW).crypto_payment.paid?
    body = payload("mobile_money.collection.completed", collection_data("status" => "completed"))
    event = Kemypay::Webhook.construct_event(body, header(body), WHSEC, now: NOW)
    assert event.mobile_money_collection.completed?
    assert_nil event.payment_session
  end

  def test_wrong_secret_or_changed_body
    body = payload
    error = assert_raises(Kemypay::SignatureVerificationError) do
      Kemypay::Webhook.construct_event(body, header(body, secret: "whsec_fake_other"), WHSEC, now: NOW)
    end
    assert_match(/Signature mismatch/, error.message)
    refute_includes error.message, WHSEC
    assert_raises(Kemypay::SignatureVerificationError) do
      Kemypay::Webhook.construct_event("#{body} ", header(body), WHSEC, now: NOW)
    end
  end

  def test_tolerance_of_five_minutes_both_ways
    body = payload
    assert Kemypay::Webhook.verify_signature(body, header(body), WHSEC, now: NOW + 300)
    assert Kemypay::Webhook.verify_signature(body, header(body), WHSEC, now: NOW - 300)
    assert_raises(Kemypay::SignatureVerificationError) { Kemypay::Webhook.verify_signature(body, header(body), WHSEC, now: NOW + 301) }
    assert_raises(Kemypay::SignatureVerificationError) { Kemypay::Webhook.verify_signature(body, header(body), WHSEC, now: NOW - 301) }
    assert Kemypay::Webhook.verify_signature(body, header(body), WHSEC, tolerance: 1000, now: NOW + 900)
  end

  def test_malformed_headers
    body = payload
    [nil, "", "garbage", "t=#{NOW}", "v1=#{"a" * 64}", "t=abc,v1=#{"a" * 64}", "t=#{NOW},v1=short"].each do |value|
      error = assert_raises(Kemypay::SignatureVerificationError, value.inspect) do
        Kemypay::Webhook.verify_signature(body, value, WHSEC, now: NOW)
      end
      value.nil? ? assert_nil(error.signature_header) : assert_equal(value, error.signature_header)
    end
  end

  def test_several_signatures_and_uppercase_hex
    body = payload
    good = Kemypay::Webhook.compute_signature(NOW, body, WHSEC)
    assert Kemypay::Webhook.verify_signature(body, "t=#{NOW}, v1=#{"0" * 64}, v1=#{good.upcase}", WHSEC, now: NOW)
  end

  def test_not_an_event
    ["not json", "[]", '{"id":"evt_1"}'].each do |body|
      assert_raises(Kemypay::UnexpectedValueError) { Kemypay::Webhook.construct_event(body, header(body), WHSEC, now: NOW) }
    end
  end

  def test_bad_arguments
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Webhook.verify_signature("{}", "t=1,v1=x", "", now: NOW) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Webhook.verify_signature("{}", "t=1,v1=x", nil, now: NOW) }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::Webhook.verify_signature("{}", "t=1,v1=x", WHSEC, tolerance: -1) }
  end

  def test_secure_compare
    assert Kemypay::Webhook.secure_compare("abc", "abc")
    refute Kemypay::Webhook.secure_compare("abc", "abd")
    refute Kemypay::Webhook.secure_compare("abc", "abcd")
  end
end
