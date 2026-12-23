# frozen_string_literal: true

require_relative "test_helper"
require "digest"
require "find"

# Guards on what this public repository contains: no internal name, no other contact address, no real-looking key,
# crypto shown before mobile money.
class RepositoryTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SKIP_DIRS = %w[.git vendor .bundle coverage pkg tmp node_modules].freeze
  BINARY = /\.(png|jpe?g|gif|ico|gem)\z/
  SELF = File.expand_path(__FILE__)

  # Internal names are checked by their SHA-256 fingerprint, so this public file never spells them out.
  FORBIDDEN_FINGERPRINTS = %w[
    7f9f0fee24a32d38 32c002a10b29b0e3 e0cdb825437213f3 6fc5dc837b912078 697e7458abc07661
    e112c4b7454aa135 95a5bde3268419e6 cb4043b2b7f31179 7584adda721543c1 795e3469e8c7cb05
    49f5d9f0b62c96d2 7a0ee2daa155035d ffb8d58d0fdee30f
  ].freeze

  def files
    @files ||= begin
      list = []
      Find.find(ROOT) do |path|
        name = File.basename(path)
        if File.directory?(path)
          Find.prune if SKIP_DIRS.include?(name) || (path != ROOT && name.start_with?(".") && name != ".github")
          next
        end
        next if name == "OPEN_QUESTIONS.md" || name == "Gemfile.lock" || path == SELF || path.match?(BINARY)

        list << path
      end
      list
    end
  end

  def read(path)
    File.read(path, encoding: "UTF-8")
  end

  def test_names_no_payment_provider_or_internal_service
    files.each do |path|
      words = read(path).downcase.scan(/[a-z0-9-]+(?:\.[a-z0-9-]+)*/)
      found = words.select { |w| FORBIDDEN_FINGERPRINTS.include?(Digest::SHA256.hexdigest(w)[0, 16]) }
      assert_empty found, path.delete_prefix(ROOT)
    end
  end

  def test_worldwide_positioning
    files.each do |path|
      refute_match(/afri[ck]|afriq|diaspora/i, read(path), path.delete_prefix(ROOT))
    end
  end

  def test_only_contact_address_is_hi_at_kemypay
    files.each do |path|
      read(path).scan(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[a-z]{2,}/).each do |email|
        next if email.end_with?(".example") # placeholder customers of the example shop

        assert_equal "hi@kemypay.com", email, path.delete_prefix(ROOT)
      end
    end
  end

  def test_no_real_looking_key
    files.each do |path|
      text = read(path)
      refute_match(/\b(sk|pk|rk)_(live|test)_(?!fake_)[A-Za-z0-9]{12,}/, text, path.delete_prefix(ROOT))
      refute_match(/\bwhsec_(?!fake_)[A-Za-z0-9]{12,}/, text, path.delete_prefix(ROOT))
    end
  end

  def test_crypto_before_mobile_money_in_the_readme
    readme = read(File.join(ROOT, "README.md"))
    assert_operator readme.index("crypto_payments"), :<, readme.index("mobile_money_collections")
    assert_operator readme.index("### Crypto"), :<, readme.index("### Mobile money")
  end

  def test_gem_package_excludes_internal_files
    spec = Gem::Specification.load(File.join(ROOT, "kemypay.gemspec"))
    assert_equal Kemypay::VERSION, spec.version.to_s
    refute(spec.files.any? { |f| f.include?("OPEN_QUESTIONS") || f.start_with?("test/", "examples/", "docs/") })
    assert_includes spec.files, "lib/kemypay.rb"
    assert_includes spec.files, "sig/kemypay.rbs"
    assert_empty spec.runtime_dependencies
  end
end
