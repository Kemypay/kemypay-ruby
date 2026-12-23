# frozen_string_literal: true

require "net/http"

module Kemypay
  # An HTTP request built by the library, given to the HTTP client.
  #
  # @!attribute http_method [String] "GET" or "POST"
  # @!attribute url [String] full URL
  # @!attribute headers [Hash{String => String}]
  # @!attribute body [String, nil] JSON body, or nil
  HttpRequest = Struct.new(:http_method, :url, :headers, :body, keyword_init: true)

  # An HTTP answer returned by the HTTP client.
  #
  # @!attribute status [Integer]
  # @!attribute headers [Hash{String => String}] header names in lower case
  # @!attribute body [String]
  HttpResponse = Struct.new(:status, :headers, :body, keyword_init: true) do
    # @param name [String]
    # @return [String, nil]
    def header(name)
      (headers || {})[name.to_s.downcase]
    end
  end

  # Raised by an HTTP client when no answer was received. Your own client should raise it too (with
  # +timeout: true+ for a timeout), the library then turns it into an {APIConnectionError}.
  class NetworkError < StandardError
    def initialize(message = "Network error", timeout: false)
      super(message)
      @timeout = timeout
    end

    # @return [Boolean]
    def timeout?
      @timeout
    end
  end

  # The built-in HTTP client: Net::HTTP from the standard library, TLS certificates verified, redirects never
  # followed, one connection per call. Replace it with any object that responds to +call(HttpRequest) -> HttpResponse+.
  class NetHttpClient
    DEFAULT_TIMEOUT = 30
    DEFAULT_OPEN_TIMEOUT = 10

    attr_reader :timeout, :open_timeout

    # @param timeout [Numeric] seconds to read the answer (and to write the request)
    # @param open_timeout [Numeric] seconds to connect
    def initialize(timeout: DEFAULT_TIMEOUT, open_timeout: DEFAULT_OPEN_TIMEOUT)
      unless timeout.is_a?(Numeric) && timeout.positive?
        raise InvalidArgumentError,
              '"timeout" must be more than 0 seconds.'
      end
      unless open_timeout.is_a?(Numeric) && open_timeout.positive?
        raise InvalidArgumentError, '"open_timeout" must be more than 0 seconds.'
      end

      @timeout = timeout
      @open_timeout = open_timeout
    end

    # @param request [HttpRequest]
    # @return [HttpResponse]
    # @raise [NetworkError]
    def call(request)
      uri = URI.parse(request.url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER if http.use_ssl?
      http.open_timeout = open_timeout
      http.read_timeout = timeout
      http.write_timeout = timeout
      http.max_retries = 0 # the library decides what is retried, never Net::HTTP

      net_request = build(request, uri)
      response = http.start { |conn| conn.request(net_request) }
      headers = {}
      response.each_header { |name, value| headers[name.downcase] = value }
      HttpResponse.new(status: response.code.to_i, headers: headers, body: response.body.to_s)
    rescue Timeout::Error => e # Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
      raise NetworkError.new("#{e.class}: timed out", timeout: true)
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse => e
      raise NetworkError, "#{e.class}: #{e.message}"
    end

    private

    def build(request, uri)
      klass = { "GET" => Net::HTTP::Get, "POST" => Net::HTTP::Post }.fetch(request.http_method) do
        raise InvalidArgumentError, "Unsupported HTTP method #{request.http_method}."
      end
      net_request = klass.new(uri.request_uri)
      request.headers.each { |name, value| net_request[name] = value }
      net_request.body = request.body unless request.body.nil?
      net_request
    end
  end
end
