# frozen_string_literal: true

require_relative "lib/kemypay/version"

Gem::Specification.new do |spec|
  spec.name = "kemypay"
  spec.version = Kemypay::VERSION
  spec.authors = ["KemyPay Team"]
  spec.email = ["hi@kemypay.com"]
  spec.summary = "Official Ruby library of the KemyPay API: crypto payments worldwide, and mobile money."
  spec.description = "Get paid in crypto by customers anywhere in the world, and by mobile money where that is how " \
                     "they pay. Payment sessions, crypto payments, mobile money and verified webhooks, from your " \
                     "Ruby or Rails server. No runtime dependency."
  spec.homepage = "https://kemypay.com"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata = {
    "homepage_uri" => "https://kemypay.com",
    "documentation_uri" => "https://docs.kemypay.com",
    "source_code_uri" => "https://github.com/Kemypay/kemypay-ruby",
    "changelog_uri" => "https://github.com/Kemypay/kemypay-ruby/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "https://github.com/Kemypay/kemypay-ruby/issues",
    "support_uri" => "mailto:hi@kemypay.com",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*.rb", "sig/**/*.rbs", "README.md", "LICENSE", "CHANGELOG.md"].sort
  end
  spec.require_paths = ["lib"]
end
