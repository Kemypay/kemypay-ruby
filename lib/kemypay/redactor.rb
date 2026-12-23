# frozen_string_literal: true

module Kemypay
  # Masks anything that looks like a KemyPay key or webhook secret, so that no secret ever ends up in an error message
  # or a log line.
  #
  # @api private
  module Redactor
    KEY_PATTERN = /\b(sk|pk)_(test|live)_[A-Za-z0-9_-]+/
    SECRET_PATTERN = /\bwhsec_[A-Za-z0-9_-]+/

    module_function

    # @param text [String]
    # @return [String]
    def clean(text)
      text.to_s.gsub(KEY_PATTERN, '\1_\2_***').gsub(SECRET_PATTERN, "whsec_***")
    end
  end
end
