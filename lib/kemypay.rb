# frozen_string_literal: true

require "json"
require "openssl"
require "securerandom"
require "uri"

require_relative "kemypay/version"
require_relative "kemypay/errors"
require_relative "kemypay/redactor"
require_relative "kemypay/http_client"
require_relative "kemypay/api_object"
require_relative "kemypay/resources"
require_relative "kemypay/api_requestor"
require_relative "kemypay/services"
require_relative "kemypay/client"
require_relative "kemypay/publishable_key"
require_relative "kemypay/webhook"

# The official Ruby library of the KemyPay API: get paid in crypto by customers anywhere in the world, and by mobile
# money where that is how they pay.
#
#   kemypay = Kemypay::Client.new(ENV.fetch("KEMYPAY_SECRET_KEY"))
#   session = kemypay.payment_sessions.create(amount: "49.00", currency: "USD", reference: "order-1042")
#   redirect_to session.url, allow_other_host: true
module Kemypay
end
