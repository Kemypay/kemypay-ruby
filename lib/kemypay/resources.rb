# frozen_string_literal: true

module Kemypay
  # How a payment session was paid (+payment_session.payment+), once it is paid.
  class PaymentSessionPayment < APIObject
    # @!method method_name
    #   @return [String] "crypto" or "mobile_money" (the API field +method+)
    field :method_name, :string, key: "method"
    # @!method mobile_money_payment
    #   @return [String, nil] mobile money: the code of the payment (see MobileMoneyCollections#retrieve)
    field :mobile_money_payment, :string?
    # @!method crypto_status
    #   @return [String, nil] crypto: final status (+paid+, +paid_over+, +wrong_amount+, +paid_late+)
    field :crypto_status, :string?

    # True when the full amount arrived: mobile money, or crypto +paid+ / +paid_over+. +wrong_amount+ (less than asked)
    # and +paid_late+ also complete the session, and return false here: decide yourself what to deliver.
    def fully_paid?
      return CryptoPayment::PAID_STATUSES.include?(crypto_status) if method_name == PaymentSession::METHOD_CRYPTO

      method_name == PaymentSession::METHOD_MOBILE_MONEY
    end
  end

  # A payment session: one payment, paid by crypto (worldwide) or mobile money, on your page or on the hosted page.
  class PaymentSession < APIObject
    STATUS_OPEN = "open"
    STATUS_COMPLETED = "completed"
    STATUS_EXPIRED = "expired"
    STATUS_CANCELLED = "cancelled"
    METHOD_CRYPTO = "crypto"
    METHOD_MOBILE_MONEY = "mobile_money"

    field :id
    field :object, :string, default: "payment_session"
    # @return [String] open, completed, expired or cancelled
    field :status
    # @return [String] decimal string in the unit of the currency, e.g. "49.00"
    field :amount
    field :currency
    field :description, :string?
    # @!method payment_methods
    #   The API field +methods+ (renamed: +methods+ is a core Ruby method).
    #   @return [Array<String>] "crypto", "mobile_money"
    field :payment_methods, :string_list, key: "methods"
    field :service_code, :string?
    field :reference, :string?
    field :customer_email, :string?
    field :metadata, :string_map
    field :return_url, :string?
    field :cancel_url, :string?
    # @return [String, nil] send it to the browser or the app (never your secret key); nil once no longer open
    field :client_secret, :string?
    # @return [String, nil] hosted payment page; nil once no longer open
    field :url, :string?
    # @return [PaymentSessionPayment, nil]
    field :payment, :object, klass: PaymentSessionPayment
    field :mode
    field :created_at, :string?
    field :expires_at
    field :completed_at, :string?
    field :cancelled_at, :string?
    field :expired_at, :string?

    def open?
      status == STATUS_OPEN
    end

    def completed?
      status == STATUS_COMPLETED
    end

    def live?
      mode == "live"
    end
  end

  # A pair (currency + network) your key can use right now.
  class CryptoAsset < APIObject
    field :currency
    field :network
    field :name
    field :decimals, :int
    field :available, :bool
    # @return [String, nil] with a test key, the test network used
    field :testnet, :string?

    # @return [String] "USDT:TRON"
    def pair
      "#{currency}:#{network}"
    end
  end

  # A transfer seen on the network for a crypto payment.
  class CryptoTransfer < APIObject
    field :txid
    field :amount
    field :from
    field :block, :int?
    field :status
    field :at
    field :counted, :bool_true
  end

  # A change of status of a crypto payment.
  class CryptoStatusChange < APIObject
    field :from, :string?
    field :to
    field :at
  end

  # A crypto payment: deposit address, exact amount to send, hosted page, signed webhooks at every step.
  class CryptoPayment < APIObject
    PAID_STATUSES = %w[paid paid_over].freeze

    field :id
    field :order_id
    field :service_code, :string?
    field :link_id, :string?
    field :status
    field :is_final, :bool
    field :currency
    field :network
    # @return [String] where the customer sends the money
    field :address
    # @return [String, nil] TON only: ALWAYS show it, a transfer without it cannot be matched
    field :memo, :string?
    field :amount
    field :network_fee
    # @return [String] amount + network fee (paid by the customer)
    field :amount_to_pay
    field :amount_received
    field :fee
    field :network_fee_charged
    field :underpaid_tolerance_percent
    field :expires_at
    field :paid_at, :string?
    field :created_at
    field :checkout_url
    # @return [Array<CryptoTransfer>, nil] only when reading one payment
    field :transfers, :object_list, klass: CryptoTransfer
    # @return [Array<CryptoStatusChange>, nil] only when reading one payment
    field :history, :object_list, klass: CryptoStatusChange

    # True for "paid" and "paid_over".
    def paid?
      PAID_STATUSES.include?(status)
    end

    def final?
      is_final
    end
  end

  # A mobile money payment: the customer approves it on their phone.
  class MobileMoneyCollection < APIObject
    STATUS_PENDING = "pending"
    STATUS_PROCESSING = "processing"
    STATUS_COMPLETED = "completed"
    STATUS_FAILED = "failed"

    field :code
    field :reference
    field :service_code
    field :status
    field :country
    field :operator
    field :phone_number
    field :currency
    field :value
    field :amount
    field :fee
    field :fee_bearer
    # @return [String] credited to the balance of the service once completed
    field :net_amount
    field :description, :string?
    field :metadata, :string_map
    field :failure_code, :string?
    field :failure_message, :string?
    field :operator_transaction_id, :string?
    field :callback_url, :string?
    field :payment_link, :string?
    field :created_at
    field :completed_at, :string?

    def completed?
      status == STATUS_COMPLETED
    end

    def failed?
      status == STATUS_FAILED
    end
  end

  # A mobile money payment link: a page for a fixed amount, paid once, valid 24 hours.
  class MobileMoneyPaymentLink < APIObject
    STATUS_ACTIVE = "active"
    STATUS_PAID = "paid"
    STATUS_EXPIRED = "expired"
    STATUS_DISABLED = "disabled"

    field :code
    field :url
    field :service_code
    field :status
    field :amount
    field :currency
    field :country, :string?
    field :description
    field :reference, :string?
    field :fee_bearer
    field :customer_email, :string?
    field :customer_name, :string?
    field :notify_customer, :bool
    field :callback_url, :string?
    field :metadata, :string_map
    field :attempts, :int
    # @return [MobileMoneyCollection, nil] once paid
    field :payment, :object, klass: MobileMoneyCollection
    field :created_at
    field :expires_at
    field :paid_at, :string?

    def active?
      status == STATUS_ACTIVE
    end
  end

  # A webhook event, returned by {Webhook.construct_event}.
  class Event < APIObject
    # @return [String] stable id: the same on every retry of a delivery, process each event once
    field :id
    # @return [String] e.g. "payment_session.completed", "crypto.payment.paid", "mobile_money.collection.completed"
    field :type
    field :created_at
    # @return [String] "test" or "live"
    field :mode
    # @return [Hash{String => Object}] the object of the event, raw
    field :data, :hash

    def live?
      mode == "live"
    end

    # @return [PaymentSession, nil] for +payment_session.*+ events
    def payment_session
      PaymentSession.construct_from(data) if type.start_with?("payment_session.")
    end

    # @return [CryptoPayment, nil] for +crypto.payment.*+ events
    def crypto_payment
      CryptoPayment.construct_from(data) if type.start_with?("crypto.payment.")
    end

    # @return [MobileMoneyCollection, nil] for +mobile_money.collection.*+ events
    def mobile_money_collection
      MobileMoneyCollection.construct_from(data) if type.start_with?("mobile_money.collection.")
    end
  end

  # A page of a list with page numbers (payment sessions, mobile money payments, payment links).
  class Page
    include Enumerable

    # @return [Array<APIObject>]
    attr_reader :data
    # @return [Integer]
    attr_reader :page, :limit, :total, :pages
    # @return [ResponseInfo]
    attr_reader :last_response

    # @api private
    def initialize(data, pagination, last_response)
      p = pagination.is_a?(Hash) ? pagination : {}
      @data = data.freeze
      @page = int(p["page"], 1)
      @limit = int(p["limit"], data.size)
      @total = int(p["total"], data.size)
      @pages = int(p["pages"], 1)
      @last_response = last_response
      freeze
    end

    def each(&)
      data.each(&)
    end

    def size
      data.size
    end
    alias count size
    alias length size

    def more?
      page < pages
    end

    # @return [Integer, nil]
    def next_page
      more? ? page + 1 : nil
    end

    private

    def int(value, default)
      return value if value.is_a?(Integer)
      return value.to_i if value.is_a?(String) && value.match?(/\A\d+\z/)

      default
    end
  end

  # A page of a list with a cursor (crypto payments).
  class CursorPage
    include Enumerable

    # @return [Array<APIObject>]
    attr_reader :data
    # @return [String, nil] pass it as +cursor+ for the next page
    attr_reader :next_cursor
    # @return [ResponseInfo]
    attr_reader :last_response

    # @api private
    def initialize(data, next_cursor, last_response)
      @data = data.freeze
      @next_cursor = next_cursor.is_a?(String) && !next_cursor.empty? ? next_cursor : nil
      @last_response = last_response
      freeze
    end

    def each(&)
      data.each(&)
    end

    def size
      data.size
    end
    alias count size
    alias length size

    def more?
      !next_cursor.nil?
    end
  end
end
