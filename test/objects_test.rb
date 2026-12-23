# frozen_string_literal: true

require_relative "test_helper"

class ObjectsTest < Minitest::Test
  include KemypayTestHelpers

  def test_raw_access_and_read_only
    session = Kemypay::PaymentSession.construct_from(session_data("new_field" => { "a" => 1 }))
    assert_equal "49.00", session["amount"]
    assert_equal "49.00", session[:amount]
    assert_equal({ "a" => 1 }, session["new_field"])
    assert session.key?(:new_field)
    assert session.frozen?
    assert session.to_h.frozen?
    assert_raises(FrozenError) { session.to_h["amount"] = "1.00" }
    assert_equal session_data("new_field" => { "a" => 1 }), JSON.parse(session.to_json)
    assert_equal session, Kemypay::PaymentSession.construct_from(session_data("new_field" => { "a" => 1 }))
  end

  def test_lenient_reading
    session = Kemypay::PaymentSession.construct_from({ "amount" => 5000, "metadata" => { "n" => 1, "x" => nil } })
    assert_equal "5000", session.amount
    assert_equal "", session.id
    assert_equal "payment_session", session.object
    assert_equal [], session.payment_methods
    assert_equal({ "n" => "1" }, session.metadata)
    assert_nil session.payment
    assert_nil session.client_secret
  end

  def test_symbol_keys_are_accepted
    payment = Kemypay::CryptoPayment.construct_from({ status: "paid_over", amount: "1.5" })
    assert payment.paid?
    assert_equal "1.5", payment.amount
  end
end
