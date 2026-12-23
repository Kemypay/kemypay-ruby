# frozen_string_literal: true

module Kemypay
  # The decoded success envelope of an API answer.
  #
  # @api private
  APIResponse = Struct.new(:data, :pagination, :info) do
    def object
      data.is_a?(Hash) ? data : {}
    end

    def objects
      data.is_a?(Array) ? data.grep(Hash) : []
    end
  end

  # Sends API calls: authentication, headers, JSON, the KemyPay envelope, typed errors and retries.
  #
  # Retries happen only for safe reads (GET), on a network error, a timeout, a 5xx answer or a 429, with a growing wait
  # (0.5 s, 1 s, 2 s… capped by +max_retry_delay+; a 429 waits +details.retry_after+). A POST is never retried: send
  # it again yourself with the same +reference+ / +order_id+, KemyPay then returns the same object.
  #
  # @api private
  class APIRequestor
    REQUEST_ID_PATTERN = /\A[A-Za-z0-9_-]{8,64}\z/

    def initialize(api_key:, api_base:, http_client:, max_retries:, initial_retry_delay:, max_retry_delay:, sleep: nil)
      @api_key = api_key
      @api_base = api_base
      @http_client = http_client
      @max_retries = max_retries
      @initial_retry_delay = initial_retry_delay
      @max_retry_delay = max_retry_delay
      @sleep = sleep || ->(seconds) { Kernel.sleep(seconds) if seconds.positive? }
    end

    # Never show the key, even in an inspect or a log of the client.
    def inspect
      "#<#{self.class.name} api_base=#{@api_base.inspect}>"
    end

    # @param method [String] "GET" or "POST"
    # @param path [String]
    # @param query [Hash, nil]
    # @param body [Hash, nil]
    # @param opts [Hash] +request_id+: your own id (8 to 64 letters, digits, "-" or "_"), sent on every attempt
    # @return [APIResponse]
    def request(method, path, query: nil, body: nil, opts: {})
      own_id = opts[:request_id] || opts["request_id"]
      if !own_id.nil? && !(own_id.is_a?(String) && own_id.match?(REQUEST_ID_PATTERN))
        raise InvalidArgumentError, '"request_id" must be 8 to 64 letters, digits, "-" or "_".'
      end

      json = body.nil? ? nil : JSON.generate(body)
      attempt = 0
      loop do
        return send_once(method, path, query, json, own_id || self.class.new_request_id)
      rescue APIError => e
        delay = retry_delay(method, e, attempt)
        raise if delay.nil?

        @sleep.call(delay)
        attempt += 1
      end
    end

    # Random request id +req_<24 hex>+, so that every error carries an id even when the API could not answer.
    def self.new_request_id
      "req_#{SecureRandom.hex(12)}"
    end

    private

    # Seconds to wait before the next attempt, or nil when the error must be raised.
    def retry_delay(method, error, attempt)
      return nil if method != "GET" || attempt >= @max_retries

      if error.is_a?(RateLimitError)
        wait = error.retry_after || (@initial_retry_delay * (2**attempt))
        return wait <= @max_retry_delay ? wait : nil
      end
      if error.is_a?(APIConnectionError) || error.http_status >= 500
        return [@max_retry_delay,
                @initial_retry_delay * (2**attempt)].min
      end

      nil
    end

    def send_once(method, path, query, json, request_id)
      url = @api_base + path
      url += "?#{URI.encode_www_form(query)}" if query && !query.empty?

      headers = {
        "Authorization" => "Bearer #{@api_key}",
        "Accept" => "application/json",
        "User-Agent" => "KemyPay-SDK/ruby/#{VERSION} Ruby/#{RUBY_VERSION}",
        "X-KemyPay-Client" => "kemypay-ruby/#{VERSION}",
        "X-Request-ID" => request_id
      }
      headers["Content-Type"] = "application/json" unless json.nil?

      response = call_http(HttpRequest.new(http_method: method, url: url, headers: headers, body: json), method, request_id)
      decode(response, request_id)
    end

    def call_http(request, method, request_id)
      @http_client.call(request)
    rescue NetworkError, Timeout::Error, SocketError, SystemCallError, IOError => e
      timed_out = (e.respond_to?(:timeout?) && e.timeout?) || e.is_a?(Timeout::Error) || e.message.to_s.match?(/timed? ?out/i)
      hint =
        if method == "GET"
          "Check the connection and try again."
        else
          "The call may or may not have reached KemyPay: send it again with the same reference (or order_id) " \
            "to get the same object, never a second one."
        end
      raise APIConnectionError.new(
        "#{timed_out ? "No answer from KemyPay in time. " : "Could not reach KemyPay. "}#{hint} (#{Redactor.clean(e.message)})",
        code: timed_out ? "TIMEOUT" : "NETWORK_ERROR", http_status: 0, request_id: request_id
      )
    end

    def decode(response, request_id)
      status = response.status.to_i
      envelope = parse(response.body.to_s) || {}
      meta = hash_at(envelope, "meta")
      id = string_at(meta, "request_id") || string_at({ "id" => response.header("x-request-id") }, "id") || request_id

      if status.between?(200, 299) && envelope["success"] != false && envelope.key?("data")
        info = ResponseInfo.new(http_status: status, request_id: id, mode: string_at(meta, "mode"))
        return APIResponse.new(envelope["data"], envelope["pagination"].is_a?(Hash) ? envelope["pagination"] : nil, info)
      end

      raise api_error(hash_at(envelope, "error"), status, id)
    end

    def api_error(error, status, id)
      code = string_at(error, "code")
      if code.nil?
        return APIError.from_api_error(code: "API_ERROR", message: "Unexpected answer from KemyPay (HTTP #{status}).",
                                       http_status: status, request_id: id, details: {})
      end

      APIError.from_api_error(code: code, message: string_at(error, "message") || "The request was refused.",
                              http_status: status, request_id: id, details: hash_at(error, "details"))
    end

    def hash_at(hash, key)
      hash[key].is_a?(Hash) ? hash[key] : {}
    end

    # A non-empty string, or nil.
    def string_at(hash, key)
      value = hash[key]
      value.is_a?(String) && !value.empty? ? value : nil
    end

    def parse(raw)
      return nil if raw.empty?

      value = JSON.parse(raw)
      value.is_a?(Hash) ? value : nil
    rescue JSON::ParserError
      nil
    end
  end
end
