# frozen_string_literal: true

module Kemypay
  # Shared checks of the services: ids, amounts as strings, no floats anywhere.
  #
  # @api private
  class Service
    # Keys whose value must be a decimal string.
    DECIMAL_KEYS = %w[amount underpaid_tolerance_percent].freeze

    def initialize(requestor)
      @requestor = requestor
    end

    def inspect
      "#<#{self.class.name}>"
    end

    private

    def request(method, path, query: nil, body: nil, opts: {})
      @requestor.request(method, path, query: query, body: body, opts: opts || {})
    end

    # Checks an id or a code and encodes it for the URL path.
    def path_id(value, name)
      text = value.is_a?(String) ? value.strip : ""
      raise InvalidArgumentError, "The #{name} is required." if text.empty?

      URI.encode_www_form_component(text).gsub("+", "%20")
    end

    # Refuses floats (amounts are decimal strings) and checks the decimal fields.
    def body_params(input)
      input = {} if input.nil?
      raise InvalidArgumentError, "Pass the parameters as a Hash." unless input.is_a?(Hash)

      input.each_with_object({}) do |(key, value), out|
        key = key.to_s
        if DECIMAL_KEYS.include?(key) && !value.is_a?(String)
          raise InvalidArgumentError,
                "\"#{key}\" must be a decimal string, like \"25.00\", never a number: floats lose cents (got #{value.class})."
        end
        refuse_floats(value, key)
        out[key] = stringify_keys(value)
      end
    end

    def query_params(input)
      body_params(input).each_with_object({}) do |(key, value), out|
        next if value.nil?

        unless value.is_a?(String) || value.is_a?(Integer) || value == true || value == false || value.is_a?(Symbol)
          raise InvalidArgumentError, "The \"#{key}\" filter must be a string or an integer."
        end

        out[key] = value.to_s
      end
    end

    def refuse_floats(value, path)
      if value.is_a?(Float) || value.is_a?(Rational) || (defined?(BigDecimal) && value.is_a?(BigDecimal))
        raise InvalidArgumentError,
              "\"#{path}\" is a #{value.class}. KemyPay never takes floats: pass amounts as decimal strings, like \"25.00\"."
      end

      case value
      when Hash then value.each { |k, v| refuse_floats(v, "#{path}.#{k}") }
      when Array then value.each_with_index { |v, i| refuse_floats(v, "#{path}.#{i}") }
      end
    end

    def stringify_keys(value)
      case value
      when Hash then value.each_with_object({}) { |(k, v), out| out[k.to_s] = stringify_keys(v) }
      when Array then value.map { |v| stringify_keys(v) }
      when Symbol then value.to_s
      else value
      end
    end
  end

  # Payment sessions: one payment, paid by crypto (worldwide) or mobile money, on your own page with kemypay.js or on
  # the KemyPay hosted page. Server side, secret key.
  #
  # @see https://docs.kemypay.com/guides/payment-sessions
  class PaymentSessionService < Service
    # Creates a payment session (POST /payment-sessions), payable for 15 minutes.
    #
    # +amount+ (decimal string) and +currency+ are required. +reference+ makes the call idempotent: the same reference
    # with the same body returns the same session (HTTP 200); with a different body, {IdempotencyError}. Leave
    # +methods+ out to offer crypto and mobile money, or send <tt>["crypto"]</tt> / <tt>["mobile_money"]</tt>.
    #
    # @param params [Hash] amount, currency, reference, methods, service, description, return_url, cancel_url,
    #   customer_email, metadata
    # @param opts [Hash] request_id
    # @return [PaymentSession]
    def create(params = {}, opts = {})
      response = request("POST", "/payment-sessions", body: body_params(params), opts: opts)
      PaymentSession.construct_from(response.object, response.info)
    end

    # Reads a session with its status up to date (GET /payment-sessions/{id}). Use it as a safety net next to the
    # +payment_session.completed+ webhook, never the browser's word alone.
    #
    # @return [PaymentSession]
    def retrieve(id, opts = {})
      response = request("GET", "/payment-sessions/#{path_id(id, "payment session id")}", opts: opts)
      PaymentSession.construct_from(response.object, response.info)
    end

    # Cancels an open session (POST /payment-sessions/{id}/cancel). A session no longer open:
    # {InvalidRequestError} +PAYMENT_SESSION_CLOSED+.
    #
    # @return [PaymentSession]
    def cancel(id, opts = {})
      response = request("POST", "/payment-sessions/#{path_id(id, "payment session id")}/cancel", opts: opts)
      PaymentSession.construct_from(response.object, response.info)
    end

    # Lists your sessions, newest first, in the mode of your key (GET /payment-sessions).
    #
    # @param params [Hash] status (open, completed, expired, cancelled), page, limit
    # @return [Page<PaymentSession>]
    def list(params = {}, opts = {})
      response = request("GET", "/payment-sessions", query: query_params(params), opts: opts)
      Page.new(response.objects.map { |d| PaymentSession.construct_from(d) }, response.pagination, response.info)
    end
  end

  # The cryptos and networks your key can use right now.
  #
  # @see https://docs.kemypay.com/guides/crypto/overview
  class CryptoAssetService < Service
    # Lists the pairs (currency + network) open for your key (GET /crypto/assets). With a test key, +testnet+ gives
    # the test network used; pairs without a test network are not listed.
    #
    # @return [Array<CryptoAsset>]
    def list(opts = {})
      response = request("GET", "/crypto/assets", opts: opts)
      response.objects.map { |d| CryptoAsset.construct_from(d, response.info) }
    end
  end

  # Crypto payments: a deposit address, the exact amount to send and a hosted page, with signed webhooks at every step.
  #
  # @see https://docs.kemypay.com/guides/crypto/create-payment
  class CryptoPaymentService < Service
    # Creates a crypto payment (POST /crypto/payments).
    #
    # +amount+ is a decimal string in the crypto (never a Float, never in wei / sun / satoshi), with at most the
    # +decimals+ of the pair. +order_id+ makes the call idempotent: the same order_id with the same amount, pair and
    # tolerance returns the existing payment (HTTP 200). On TON, always show +memo+ to your customer.
    #
    # @param params [Hash] amount, currency, network, order_id, expires_in_minutes, underpaid_tolerance_percent
    # @return [CryptoPayment]
    def create(params = {}, opts = {})
      response = request("POST", "/crypto/payments", body: body_params(params), opts: opts)
      CryptoPayment.construct_from(response.object, response.info)
    end

    # Reads a payment with its on-chain +transfers+ and its status +history+ (GET /crypto/payments/{id}).
    #
    # @return [CryptoPayment]
    def retrieve(id, opts = {})
      response = request("GET", "/crypto/payments/#{path_id(id, "crypto payment id")}", opts: opts)
      CryptoPayment.construct_from(response.object, response.info)
    end

    # Lists your payments, newest first, in the mode of your key (GET /crypto/payments). Pass the +next_cursor+ of a
    # page as +cursor+ for the next one, or use {#each_payment}.
    #
    # @param params [Hash] status, cursor, limit
    # @return [CursorPage<CryptoPayment>]
    def list(params = {}, opts = {})
      response = request("GET", "/crypto/payments", query: query_params(params), opts: opts)
      next_cursor = response.pagination && response.pagination["next_cursor"]
      CursorPage.new(response.objects.map { |d| CryptoPayment.construct_from(d) }, next_cursor, response.info)
    end

    # Every payment matching the filters, page after page (one call per page, only when you reach it).
    # Without a block, returns a lazy Enumerator.
    #
    # @param params [Hash] status, limit
    # @yieldparam payment [CryptoPayment]
    # @return [Enumerator<CryptoPayment>, nil]
    def each_payment(params = {}, &block)
      return enum_for(:each_payment, params) unless block_given?

      params = params.dup
      loop do
        page = list(params)
        page.each(&block)
        break unless page.more?

        params[:cursor] = page.next_cursor
        params.delete("cursor")
      end
      nil
    end

    # Cancels a payment while nothing was received (POST /crypto/payments/{id}/cancel). A payment already cancelled is
    # returned again. Once money is on its way: {InvalidRequestError} +VALIDATION_ERROR+.
    #
    # @return [CryptoPayment]
    def cancel(id, opts = {})
      response = request("POST", "/crypto/payments/#{path_id(id, "crypto payment id")}/cancel", opts: opts)
      CryptoPayment.construct_from(response.object, response.info)
    end
  end

  # Mobile money payments: the customer gets a prompt on their phone and confirms with their PIN. The result arrives
  # by webhook (+mobile_money.collection.completed+ or +.failed+).
  #
  # @see https://docs.kemypay.com/guides/collections
  class MobileMoneyCollectionService < Service
    # Requests a payment (POST /mobile-money/collections).
    #
    # +reference+ makes the call safe to retry: the same request again returns the same payment (HTTP 200), your
    # customer is never charged twice. Returns the payment in status +processing+ (or +pending+).
    #
    # @param params [Hash] service, amount, currency, phone_number, reference, country, operator, fee_bearer,
    #   description, metadata, webhook_url, callback_url
    # @return [MobileMoneyCollection]
    def create(params = {}, opts = {})
      response = request("POST", "/mobile-money/collections", body: body_params(params), opts: opts)
      MobileMoneyCollection.construct_from(response.object, response.info)
    end

    # Reads a payment and its current status (GET /mobile-money/collections/{code}). Prefer webhooks to polling.
    #
    # @return [MobileMoneyCollection]
    def retrieve(code, opts = {})
      response = request("GET", "/mobile-money/collections/#{path_id(code, "mobile money payment code")}", opts: opts)
      MobileMoneyCollection.construct_from(response.object, response.info)
    end

    # Lists your payments, newest first, in the mode of your key (GET /mobile-money/collections).
    #
    # @param params [Hash] service, status (pending, processing, completed, failed), page, limit
    # @return [Page<MobileMoneyCollection>]
    def list(params = {}, opts = {})
      response = request("GET", "/mobile-money/collections", query: query_params(params), opts: opts)
      Page.new(response.objects.map { |d| MobileMoneyCollection.construct_from(d) }, response.pagination, response.info)
    end
  end

  # Mobile money payment links: a page for a fixed amount to share (WhatsApp, SMS, email), paid once, valid 24 hours.
  #
  # @see https://docs.kemypay.com/guides/payment-links
  class MobileMoneyPaymentLinkService < Service
    # Creates a payment link (POST /mobile-money/payment-links). Share its +url+.
    #
    # @param params [Hash] service, amount, currency, description, country, reference, fee_bearer, customer_email,
    #   customer_name, notify_customer, callback_url, metadata
    # @return [MobileMoneyPaymentLink]
    def create(params = {}, opts = {})
      response = request("POST", "/mobile-money/payment-links", body: body_params(params), opts: opts)
      MobileMoneyPaymentLink.construct_from(response.object, response.info)
    end

    # Reads a link, its status and, once paid, the payment (GET /mobile-money/payment-links/{code}).
    #
    # @return [MobileMoneyPaymentLink]
    def retrieve(code, opts = {})
      response = request("GET", "/mobile-money/payment-links/#{path_id(code, "payment link code")}", opts: opts)
      MobileMoneyPaymentLink.construct_from(response.object, response.info)
    end

    # Closes an +active+ link at once: the page refuses any new payment (POST /mobile-money/payment-links/{code}/disable).
    #
    # @return [MobileMoneyPaymentLink]
    def disable(code, opts = {})
      response = request("POST", "/mobile-money/payment-links/#{path_id(code, "payment link code")}/disable",
                         opts: opts)
      MobileMoneyPaymentLink.construct_from(response.object, response.info)
    end

    # Lists your links, newest first, in the mode of your key (GET /mobile-money/payment-links).
    #
    # @param params [Hash] service, status (active, paid, expired, disabled), page, limit
    # @return [Page<MobileMoneyPaymentLink>]
    def list(params = {}, opts = {})
      response = request("GET", "/mobile-money/payment-links", query: query_params(params), opts: opts)
      Page.new(response.objects.map do |d|
        MobileMoneyPaymentLink.construct_from(d)
      end, response.pagination, response.info)
    end
  end
end
