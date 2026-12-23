# frozen_string_literal: true

module Kemypay
  # Base class of every error raised by this library: rescue it to handle them all.
  class Error < StandardError; end

  # A wrong argument, detected before any call: a Float amount, a publishable key on the server, an empty id…
  class InvalidArgumentError < Error; end

  # An API call failed. Every API error carries a stable {#code} (match on it, never on the message), a readable
  # message, {#details} (field errors, +retry_after+, +reason+…), the {#http_status} and the {#request_id}.
  #
  # Subclasses let you rescue a family of errors:
  #
  # - {AuthenticationError}  401: missing, wrong or revoked key, or the wrong kind of key
  # - {PermissionError}      403: allowed IP, business account, verification, service not active…
  # - {InvalidRequestError}  400, 404, 409, 422: a field, an id or a state is wrong ({NotFoundError}, {IdempotencyError})
  # - {RateLimitError}       429: too many calls, wait {#retry_after} seconds
  # - {APIConnectionError}   no answer: network error or timeout (HTTP status 0)
  #
  # The message never contains your API key: any key-like text is masked.
  class APIError < Error
    # @return [String] stable error code, for example +VALIDATION_ERROR+, +PAYMENT_SESSION_CLOSED+, +NETWORK_ERROR+
    attr_reader :code
    # @return [Integer] HTTP status of the answer; 0 when no answer was received
    attr_reader :http_status
    # @return [String, nil] request id (+meta.request_id+, also in the X-Request-ID header). Quote it to hi@kemypay.com.
    attr_reader :request_id
    # @return [Hash{String => Object}] extra details sent by the API
    attr_reader :details

    # @param message [String]
    # @param code [String]
    # @param http_status [Integer]
    # @param request_id [String, nil]
    # @param details [Hash]
    def initialize(message, code:, http_status: 0, request_id: nil, details: {})
      super(Redactor.clean(message))
      @code = code
      @http_status = http_status
      @request_id = request_id
      @details = (details || {}).each_with_object({}) { |(k, v), out| out[k.to_s] = v }.freeze
    end

    # Builds the right subclass for an API error answer.
    #
    # @return [APIError]
    def self.from_api_error(code:, message:, http_status:, request_id:, details:)
      klass =
        if code == "RATE_LIMIT_EXCEEDED" || http_status == 429 then RateLimitError
        elsif code == "IDEMPOTENCY_CONFLICT" then IdempotencyError
        elsif http_status == 401 then AuthenticationError
        elsif http_status == 403 then PermissionError
        elsif http_status == 404 then NotFoundError
        elsif [400, 409, 422].include?(http_status) then InvalidRequestError
        else APIError
        end
      klass.new(message, code: code, http_status: http_status, request_id: request_id, details: details)
    end

    # Field errors of a +VALIDATION_ERROR+ (field name => message), ready to show next to your own form fields.
    #
    # @return [Hash{String => String}]
    def field_errors
      return {} unless code == "VALIDATION_ERROR"

      details.select { |_k, v| v.is_a?(String) }
    end

    # Seconds to wait before retrying (+details.retry_after+), when the API sends it.
    #
    # @return [Integer, nil]
    def retry_after
      value = details["retry_after"]
      return [value, 0].max if value.is_a?(Integer)
      return value.to_i if value.is_a?(String) && value.match?(/\A\d+\z/)

      nil
    end
  end

  # 401: missing, wrong or revoked key, or the wrong kind of key.
  class AuthenticationError < APIError; end

  # 403: IP not allowed, business account required, business not verified yet, service not active…
  class PermissionError < APIError; end

  # 400, 404, 409, 422: a field, an id or a state is wrong. See {APIError#field_errors} and {APIError#details}.
  class InvalidRequestError < APIError; end

  # 404 +RESOURCE_NOT_FOUND+: no object with this id in your account, in the mode of your key.
  class NotFoundError < InvalidRequestError; end

  # 409 +IDEMPOTENCY_CONFLICT+: a reference reused with a different body. Send the same body to get the first result,
  # or use a new reference.
  class IdempotencyError < InvalidRequestError; end

  # 429 +RATE_LIMIT_EXCEEDED+: too many calls. Wait {APIError#retry_after} seconds. Safe (GET) calls are retried for
  # you, within +max_retries+ and +max_retry_delay+.
  class RateLimitError < APIError; end

  # No answer from KemyPay: network error (+NETWORK_ERROR+) or timeout (+TIMEOUT+). For a create, send the same request
  # again with the same reference (or order_id): KemyPay returns the same object, never a second one.
  class APIConnectionError < APIError; end

  # The webhook could not be verified: missing or malformed X-KemyPay-Signature header, wrong signature (wrong secret,
  # or a body changed on the way), or a timestamp outside the tolerance (replayed or delayed delivery).
  # Answer 400 and do not process the event.
  class SignatureVerificationError < Error
    # @return [String, nil] the X-KemyPay-Signature header received (it contains no secret)
    attr_reader :signature_header

    def initialize(message, signature_header = nil)
      super(message)
      @signature_header = signature_header
    end
  end

  # The webhook is correctly signed, but its body is not a KemyPay event.
  class UnexpectedValueError < Error; end
end
