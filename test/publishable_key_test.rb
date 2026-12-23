# frozen_string_literal: true

require_relative "test_helper"

class PublishableKeyTest < Minitest::Test
  def test_accepts_publishable_keys
    assert_equal "pk_test_fake_abc", Kemypay::PublishableKey.check(" pk_test_fake_abc ")
    assert_equal "live", Kemypay::PublishableKey.mode("pk_live_fake_abc")
    assert_equal "test", Kemypay::PublishableKey.mode("pk_test_fake_abc")
  end

  def test_refuses_a_secret_key_without_echoing_it
    error = assert_raises(Kemypay::InvalidArgumentError) { Kemypay::PublishableKey.check("sk_live_fake_abc") }
    assert_match(/Never send your secret key/, error.message)
    refute_includes error.message, "sk_live_fake_abc"
  end

  def test_refuses_anything_else
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::PublishableKey.check("") }
    assert_raises(Kemypay::InvalidArgumentError) { Kemypay::PublishableKey.check("whsec_fake_abc") }
  end
end
