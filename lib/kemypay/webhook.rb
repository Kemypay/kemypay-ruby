# frozen_string_literal: true

module Kemypay
  # Verification of KemyPay webhooks.
  #
  # Every delivery carries <tt>X-KemyPay-Signature: t=<unix timestamp>,v1=<hex></tt>, where
  # <tt>v1 = HMAC-SHA256(key: your endpoint secret, message: "<timestamp>.<raw body>")</tt>.
  #
  #   event = Kemypay::Webhook.construct_event(
  #     request.raw_post,                          # the RAW body, never a re-encoded JSON
  #     request.headers["X-KemyPay-Signature"],
  #     ENV.fetch("KEMYPAY_WEBHOOK_SECRET")
  #   )
  module Webhook
    SIGNATURE_HEADER = "X-KemyPay-Signature"
    # Rack name of the header, for env-based frameworks.
    RACK_HEADER = "HTTP_X_KEMYPAY_SIGNATURE"
    # Deliveries older (or newer) than this many seconds are refused, to block replayed requests.
    DEFAULT_TOLERANCE = 300

    module_function

    # Verifies the signature and the age of a delivery, then returns the event.
    #
    # @param payload [String] the raw body received (exact bytes)
    # @param signature_header [String, nil] the value of the X-KemyPay-Signature header
    # @param secret [String] the signing secret of your endpoint (or the webhook_secret of the service)
    # @param tolerance [Integer] maximum age of the delivery in seconds (default 300 = 5 minutes)
    # @param now [Integer, nil] current Unix time (tests only)
    # @return [Event]
    # @raise [SignatureVerificationError] missing or malformed header, wrong signature, too old or too new
    # @raise [UnexpectedValueError] correctly signed, but not a KemyPay event
    def construct_event(payload, signature_header, secret, tolerance: DEFAULT_TOLERANCE, now: nil)
      verify_signature(payload, signature_header, secret, tolerance: tolerance, now: now)

      begin
        data = JSON.parse(payload.to_s)
      rescue JSON::ParserError => e
        raise UnexpectedValueError, "The webhook body is not valid JSON: #{e.message[0, 200]}"
      end
      unless data.is_a?(Hash) && data["id"].is_a?(String) && data["type"].is_a?(String)
        raise UnexpectedValueError, 'The webhook body is not a KemyPay event (no "id" or "type").'
      end

      Event.construct_from(data)
    end

    # Verifies the signature and the age of a delivery, without decoding it.
    #
    # @return [true]
    # @raise [SignatureVerificationError]
    def verify_signature(payload, signature_header, secret, tolerance: DEFAULT_TOLERANCE, now: nil)
      if !secret.is_a?(String) || secret.strip.empty?
        raise InvalidArgumentError, "Pass the signing secret of your webhook endpoint (Developers → Webhooks)."
      end
      raise InvalidArgumentError, "The tolerance must be 0 or more seconds." unless tolerance.is_a?(Integer) && tolerance >= 0

      timestamp, signatures = parse_header(signature_header.to_s)
      if timestamp.nil? || signatures.empty?
        raise SignatureVerificationError.new(
          'Missing or malformed X-KemyPay-Signature header (expected "t=<timestamp>,v1=<signature>").', signature_header
        )
      end

      now ||= Time.now.to_i
      if (now - timestamp).abs > tolerance
        raise SignatureVerificationError.new(
          "Timestamp outside the tolerance of #{tolerance} seconds: replayed or delayed delivery.", signature_header
        )
      end

      expected = compute_signature(timestamp, payload, secret)
      return true if signatures.any? { |signature| secure_compare(expected, signature) }

      raise SignatureVerificationError.new(
        "Signature mismatch: check the secret of the endpoint, and verify the raw body exactly as received.",
        signature_header
      )
    end

    # The v1 signature KemyPay computes for this timestamp and raw body.
    #
    # @return [String] lowercase hex
    def compute_signature(timestamp, payload, secret)
      OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{payload}")
    end

    # Builds a signature header, for your own tests (never needed in production).
    #
    # @return [String] "t=…,v1=…"
    def generate_test_header(payload, secret, timestamp: nil)
      timestamp ||= Time.now.to_i
      "t=#{timestamp},v1=#{compute_signature(timestamp, payload, secret)}"
    end

    # Parses "t=1766401200,v1=abc…" (several v1 are accepted, during a secret rotation for example).
    #
    # @api private
    def parse_header(header)
      timestamp = nil
      signatures = []
      header.split(",").each do |item|
        key, value = item.strip.split("=", 2)
        next if value.nil?

        if key == "t" && value.match?(/\A\d{1,12}\z/)
          timestamp = value.to_i
        elsif key == "v1" && value.match?(/\A[0-9a-fA-F]{64}\z/)
          signatures << value.downcase
        end
      end
      [timestamp, signatures]
    end

    # Constant-time comparison of two strings of the same length.
    #
    # @api private
    def secure_compare(left, right)
      return false unless left.bytesize == right.bytesize

      if OpenSSL.respond_to?(:fixed_length_secure_compare)
        OpenSSL.fixed_length_secure_compare(left, right)
      else
        result = 0
        left.bytes.zip(right.bytes) { |a, b| result |= a ^ b }
        result.zero?
      end
    end
  end
end
