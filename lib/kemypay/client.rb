# frozen_string_literal: true

module Kemypay
  # The KemyPay API client, for your server. Create it once with your secret key and reuse it (it is thread-safe).
  #
  #   kemypay = Kemypay::Client.new(ENV.fetch("KEMYPAY_SECRET_KEY"))
  #   session = kemypay.payment_sessions.create(amount: "49.00", currency: "USD", reference: "order-1042")
  #
  # Options (all optional):
  #
  # | Option            | Default                      | Meaning                                                        |
  # |-------------------|------------------------------|----------------------------------------------------------------|
  # | +api_base+        | https://api.kemypay.com/v1   | API base URL (https only, http://localhost for local tests)    |
  # | +timeout+         | 30                           | Seconds to read an answer (built-in client only)               |
  # | +open_timeout+    | 10                           | Seconds to connect (built-in client only)                      |
  # | +max_retries+     | 2                            | Retries of a safe read (GET) after a network error, 5xx or 429 |
  # | +max_retry_delay+ | 8                            | Longest wait between two retries, in seconds                   |
  # | +http_client+     | {NetHttpClient}              | Any object with +call(HttpRequest) -> HttpResponse+            |
  class Client
    DEFAULT_API_BASE = "https://api.kemypay.com/v1"
    DEFAULT_MAX_RETRIES = 2
    DEFAULT_MAX_RETRY_DELAY = 8.0
    INITIAL_RETRY_DELAY = 0.5

    SECRET_TEST = "sk_test_"
    SECRET_LIVE = "sk_live_"
    OPTIONS = %i[api_base timeout open_timeout max_retries max_retry_delay http_client sleep].freeze
    LOCAL_HOSTS = %w[localhost 127.0.0.1 ::1 [::1]].freeze

    # @return [String] "test" for a sk_test_ key, "live" for a sk_live_ key
    attr_reader :mode
    # @return [String]
    attr_reader :api_base
    # @return [PaymentSessionService]
    attr_reader :payment_sessions
    # @return [CryptoAssetService]
    attr_reader :crypto_assets
    # @return [CryptoPaymentService]
    attr_reader :crypto_payments
    # @return [MobileMoneyCollectionService]
    attr_reader :mobile_money_collections
    # @return [MobileMoneyPaymentLinkService]
    attr_reader :mobile_money_payment_links

    # @param secret_key [String] sk_test_… or sk_live_…
    # @param options [Hash] see the table above
    # @raise [InvalidArgumentError]
    def initialize(secret_key, **options)
      key = secret_key.to_s.strip
      @mode = self.class.send(:check_key, key)

      unknown = options.keys - OPTIONS
      unless unknown.empty?
        raise InvalidArgumentError,
              "Unknown option(s): #{unknown.join(", ")}. Valid options: #{(OPTIONS - [:sleep]).join(", ")}."
      end

      @api_base = self.class.send(:check_api_base, options.fetch(:api_base, DEFAULT_API_BASE))
      max_retries = options.fetch(:max_retries, DEFAULT_MAX_RETRIES)
      unless max_retries.is_a?(Integer) && max_retries.between?(0, 10)
        raise InvalidArgumentError, '"max_retries" must be an integer between 0 and 10.'
      end

      max_retry_delay = options.fetch(:max_retry_delay, DEFAULT_MAX_RETRY_DELAY)
      unless max_retry_delay.is_a?(Numeric) && max_retry_delay >= 0
        raise InvalidArgumentError, '"max_retry_delay" must be 0 or more (seconds).'
      end

      http_client = options[:http_client] || NetHttpClient.new(
        timeout: options.fetch(:timeout, NetHttpClient::DEFAULT_TIMEOUT),
        open_timeout: options.fetch(:open_timeout, NetHttpClient::DEFAULT_OPEN_TIMEOUT)
      )
      raise InvalidArgumentError, '"http_client" must respond to call(request).' unless http_client.respond_to?(:call)

      requestor = APIRequestor.new(
        api_key: key, api_base: @api_base, http_client: http_client,
        max_retries: max_retries, initial_retry_delay: [INITIAL_RETRY_DELAY, max_retry_delay.to_f].min,
        max_retry_delay: max_retry_delay.to_f, sleep: options[:sleep]
      )
      @payment_sessions = PaymentSessionService.new(requestor)
      @crypto_assets = CryptoAssetService.new(requestor)
      @crypto_payments = CryptoPaymentService.new(requestor)
      @mobile_money_collections = MobileMoneyCollectionService.new(requestor)
      @mobile_money_payment_links = MobileMoneyPaymentLinkService.new(requestor)
      freeze
    end

    def live?
      mode == "live"
    end

    def test?
      mode == "test"
    end

    # Never shows the key.
    def inspect
      "#<#{self.class.name} mode=#{mode} api_base=#{api_base.inspect}>"
    end
    alias to_s inspect

    class << self
      private

      def check_key(key)
        if key.empty?
          raise InvalidArgumentError,
                'Pass your secret key: Kemypay::Client.new("sk_test_…"). Find it in Developers → API keys of your KemyPay space.'
        end
        if key.start_with?("pk_")
          raise InvalidArgumentError,
                "This is a publishable key (pk_…): it only works in the browser or the app, with kemypay.js. " \
                "Use your secret key (sk_test_… or sk_live_…) on your server."
        end
        return "test" if key.start_with?(SECRET_TEST)
        return "live" if key.start_with?(SECRET_LIVE)

        raise InvalidArgumentError,
              "A secret key starts with sk_test_ or sk_live_. Find it in Developers → API keys of your KemyPay space."
      end

      def check_api_base(value)
        base = value.to_s.strip.sub(%r{/+\z}, "")
        uri = begin
          URI.parse(base)
        rescue URI::InvalidURIError
          nil
        end
        host = uri&.host.to_s.downcase
        raise InvalidArgumentError, "\"api_base\" is not a valid URL: #{base}" if host.empty?

        scheme = uri.scheme.to_s.downcase
        unless scheme == "https" || (scheme == "http" && LOCAL_HOSTS.include?(host))
          raise InvalidArgumentError, '"api_base" must use https:// (http:// is accepted for localhost only).'
        end

        base
      end
    end
  end
end
