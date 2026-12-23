# frozen_string_literal: true

module Kemypay
  # Information about the HTTP answer that produced an object.
  class ResponseInfo
    # @return [Integer]
    attr_reader :http_status
    # @return [String]
    attr_reader :request_id
    # @return [String, nil] "test" or "live" (+meta.mode+)
    attr_reader :mode

    def initialize(http_status:, request_id:, mode: nil)
      @http_status = http_status
      @request_id = request_id
      @mode = mode
      freeze
    end

    # True when a create returned an existing object (same reference or order_id): HTTP 200 instead of 201.
    def replay?
      http_status == 200
    end
  end

  # Base of every object returned by the API: read-only, typed readers (snake_case, like the API) and the raw hash.
  #
  #   payment.amount_to_pay      # typed reader
  #   payment["amount_to_pay"]   # raw field, also for fields added after this version
  #   payment.to_h               # the object exactly as the API sent it
  #
  # Amounts and dates stay strings, exactly as sent by the API: no Float, no lost decimal.
  class APIObject
    class << self
      # Declares the typed readers of a resource.
      #
      # @api private
      def field(name, type = :string, key: name.to_s, klass: nil, default: nil)
        fields[name] = [type, key, klass, default]
        define_method(name) { @values[name] }
      end

      # @api private
      def fields
        @fields ||= {}
      end

      # Builds the object from the hash of the API.
      #
      # @param data [Hash]
      # @param last_response [ResponseInfo, nil]
      def construct_from(data, last_response = nil)
        new(data.is_a?(Hash) ? data : {}, last_response)
      end
    end

    # @return [ResponseInfo, nil] the HTTP answer that produced this object (nil inside lists and events)
    attr_reader :last_response

    # @api private
    def initialize(raw, last_response = nil)
      @raw = deep_freeze(stringify(raw))
      @last_response = last_response
      @values = {}
      self.class.fields.each { |name, (type, key, klass, default)| @values[name] = read(type, key, klass, default) }
      freeze
    end

    # Raw field of the API answer.
    #
    # @param key [String, Symbol]
    def [](key)
      @raw[key.to_s]
    end

    # @param key [String, Symbol]
    def key?(key)
      @raw.key?(key.to_s)
    end

    # The object exactly as the API sent it (string keys, frozen).
    #
    # @return [Hash{String => Object}]
    def to_h
      @raw
    end
    alias to_hash to_h

    def to_json(*args)
      @raw.to_json(*args)
    end

    def ==(other)
      other.class == self.class && other.to_h == to_h
    end
    alias eql? ==

    def hash
      [self.class, @raw].hash
    end

    def inspect
      id = @raw["id"] || @raw["code"]
      "#<#{self.class.name}#{" #{id}" if id} #{@raw.inspect}>"
    end

    private

    def read(type, key, klass, default) # rubocop:disable Metrics/CyclomaticComplexity
      value = @raw[key]
      case type
      when :string then string(value) || default || ""
      when :string? then string(value)
      when :int then integer(value) || default || 0
      when :int? then integer(value)
      when :bool then value == true
      when :bool_true then value != false
      when :string_list then value.is_a?(Array) ? value.grep(String).freeze : [].freeze
      when :string_map then string_map(value)
      when :hash then value.is_a?(Hash) ? value : {}.freeze
      when :object then value.is_a?(Hash) ? klass.construct_from(value) : nil
      when :object_list then value.is_a?(Array) ? value.grep(Hash).map { |v| klass.construct_from(v) }.freeze : nil
      else raise ArgumentError, "unknown field type #{type}"
      end
    end

    def string(value)
      return value if value.is_a?(String)
      return value.to_s if value.is_a?(Integer)

      nil
    end

    def integer(value)
      return value if value.is_a?(Integer)
      return value.to_i if value.is_a?(String) && value.match?(/\A-?\d+\z/)

      nil
    end

    def string_map(value)
      return {}.freeze unless value.is_a?(Hash)

      value.each_with_object({}) do |(k, v), out|
        out[k.to_s] = v.to_s if v.is_a?(String) || v.is_a?(Integer)
      end.freeze
    end

    def stringify(value)
      case value
      when Hash then value.each_with_object({}) { |(k, v), out| out[k.to_s] = stringify(v) }
      when Array then value.map { |v| stringify(v) }
      else value
      end
    end

    def deep_freeze(value)
      case value
      when Hash then value.each_value { |v| deep_freeze(v) }
      when Array then value.each { |v| deep_freeze(v) }
      end
      value.freeze
    end
  end
end
