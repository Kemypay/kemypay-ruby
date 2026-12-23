# frozen_string_literal: true

module Kemypay
  # Checks the key you put in a web page or a mobile app before it leaves your server.
  #
  # The browser and the app may only receive a publishable key (pk_test_… / pk_live_…). A secret key (sk_…) there would
  # give anyone full access to your account: this check refuses it with a clear error.
  #
  #   @publishable_key = Kemypay::PublishableKey.check(ENV.fetch("KEMYPAY_PUBLISHABLE_KEY"))
  module PublishableKey
    module_function

    # Returns the trimmed publishable key, or raises if it is a secret key or not a KemyPay publishable key.
    #
    # @param key [String]
    # @return [String]
    # @raise [InvalidArgumentError]
    def check(key)
      key = key.to_s.strip
      if key.start_with?("sk_")
        raise InvalidArgumentError,
              "Never send your secret key (sk_…) to a browser or an app: anyone can read it there. Use your publishable " \
              "key (pk_…), keep the secret key on your server, and revoke this secret key if it was ever published."
      end
      unless key.start_with?("pk_test_") || key.start_with?("pk_live_")
        raise InvalidArgumentError,
              "A publishable key starts with pk_test_ or pk_live_. Find it in Developers → API keys of your KemyPay space."
      end

      key
    end

    # @return [String] "test" or "live", from the prefix of a publishable key
    def mode(key)
      check(key).start_with?("pk_live_") ? "live" : "test"
    end
  end
end
