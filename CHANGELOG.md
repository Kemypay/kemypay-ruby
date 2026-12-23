# Changelog

All notable changes to the `kemypay` gem are listed here. The project follows [Semantic Versioning](https://semver.org).

## 0.1.0 — 2026-12-23

First version.

- `Kemypay::Client` for your server: secret key (`sk_test_` / `sk_live_`), publishable keys refused, https only.
- Payment sessions: `create`, `retrieve`, `cancel`, `list`.
- Crypto: `crypto_assets.list`; `crypto_payments.create`, `retrieve` (with transfers and history), `cancel`, `list`
  (cursor) and `each_payment`.
- Mobile money: `mobile_money_collections.create`, `retrieve`, `list`; `mobile_money_payment_links.create`,
  `retrieve`, `disable`, `list`.
- Frozen objects with typed readers, raw hash always available (`to_h`, `object["field"]`), `last_response`.
- Typed errors with stable code, details, HTTP status and request id; keys and webhook secrets masked in messages.
- Automatic retries of reads (network errors, timeouts, 5xx, 429) with a growing, capped wait; writes never retried.
- `Kemypay::Webhook.construct_event`: HMAC-SHA256 signature checked in constant time, 5-minute tolerance, typed events.
- `Kemypay::PublishableKey.check`: refuses a secret key before it reaches a page or an app.
- No runtime dependency (`Net::HTTP`, `OpenSSL`); any HTTP client can be plugged in. RBS signatures in `sig/`.
- Checkout example in plain Ruby (WEBrick) with kemypay.js, and a Rails guide in the README.
