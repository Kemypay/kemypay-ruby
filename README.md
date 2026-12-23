# KemyPay Ruby

**Get paid in crypto by customers anywhere in the world, and by mobile money where that is how they pay. From your Ruby
or Rails server, in a few lines, with typed objects and verified webhooks.**

`kemypay` is the official Ruby library of the [KemyPay](https://kemypay.com) API, for your server. It creates payments
with your **secret key** and verifies the webhooks KemyPay sends you. In the browser, use
[kemypay.js](https://docs.kemypay.com/guides/kemypay-js) with your publishable key.

- **Crypto, worldwide**: stablecoins (USDT, USDC) and major coins on the networks your customers already use. You get
  the deposit address, the exact amount to send and a hosted page.
- **Mobile money**, in the countries where people pay from their phone: the customer approves on their phone.
- **Payment sessions**: one payment, crypto and mobile money, on your own page (kemypay.js) or on the KemyPay hosted
  page, in 38 languages.
- **Typed**: read-only objects with documented readers, RBS signatures in `sig/`, plus the raw hash.
- **Safe by default**: amounts are strings (floats are refused), reads are retried for you, writes are never sent twice,
  your keys never appear in an error message.
- **No dependency**: Ruby 3.1+, `Net::HTTP` and `OpenSSL` from the standard library. Bring your own HTTP client if
  you want.

```ruby
kemypay = Kemypay::Client.new(ENV.fetch("KEMYPAY_SECRET_KEY"))

# One payment, crypto (worldwide) and mobile money: send the customer to the hosted page
session = kemypay.payment_sessions.create(
  amount: "49.00",          # always a string
  currency: "USD",
  reference: "order-1042"   # idempotent: a retry never creates a second payment
)
redirect_to session.url, allow_other_host: true
```

> **See it running first:** the [checkout example](#the-checkout-example) (payment session on the server, kemypay.js in
> the page, verified webhooks) runs on your machine in 5 minutes. **On Rails?** Jump to [Rails](#rails).
>
> **Full documentation:** [docs.kemypay.com](https://docs.kemypay.com).

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/hosted-page-choice.png" alt="KemyPay hosted page: the customer chooses crypto or mobile money" width="720"></p>
<p align="center"><sub>One payment session, two ways to pay: crypto from anywhere, or mobile money. Hosted by KemyPay, in 38 languages.</sub></p>

---

## Contents

- [What you can collect](#what-you-can-collect)
- [Requirements](#requirements)
- [Install](#install)
- [Quick start](#quick-start)
  - [Payment sessions (crypto and mobile money)](#1-payment-sessions-crypto-and-mobile-money)
  - [Crypto payments](#2-crypto-payments)
  - [Mobile money](#3-mobile-money)
- [The checkout example](#the-checkout-example)
- [Rails](#rails)
- [Webhooks](#webhooks)
- [Errors](#errors)
- [Retries and idempotency](#retries-and-idempotency)
- [Objects and raw data](#objects-and-raw-data)
- [Lists and pagination](#lists-and-pagination)
- [Configuration](#configuration)
- [Test mode](#test-mode)
- [Going live](#going-live)
- [Security](#security)
- [API coverage](#api-coverage)
- [Development](#development)
- [Support](#support)

## What you can collect

You price in **your** currency (USD by default, EUR or another one), and the customer pays the way they already pay.

### Crypto, from customers anywhere in the world

Stablecoins and major coins, on the networks people already use. KemyPay converts your price, gives the exact amount
to send (network fee included), the address and a QR code, watches the network and tells you when the money is in.

| Network | Cryptos |
|---|---|
| Tron | USDT, TRX |
| Ethereum | USDC, ETH, USDT |
| Base | USDC, ETH |
| Arbitrum | USDC, ETH, USDT |
| Optimism | USDC, ETH, USDT |
| BNB Chain | BNB, USDT, USDC |
| Polygon | USDC, POL, USDT |
| Solana | USDC, SOL, USDT |
| TON | TON, USDT |
| Bitcoin, Litecoin, Dogecoin | BTC, LTC, DOGE |

This is the catalog: pairs are opened one by one. The pairs open for your key right now come from
`kemypay.crypto_assets.list` (and, inside a session, from kemypay.js): never hard-code them. Crypto is offered for
amounts worth at least 1 USD, in any currency with a daily exchange rate. Details:
[Crypto payments](https://docs.kemypay.com/guides/crypto/overview).

### Mobile money, where that is how people pay

The customer types their phone number and approves the payment on their phone. **12 countries, 24 operators**:

| Country | Operators |
|---|---|
| Benin | MTN, Moov |
| Cameroon | MTN, Orange |
| Congo-Brazzaville | MTN, Airtel |
| Côte d'Ivoire | MTN, Orange |
| DR Congo | Vodacom M-Pesa, Airtel, Orange |
| Gabon | Airtel, Moov |
| Kenya | M-Pesa |
| Rwanda | MTN, Airtel |
| Senegal | Orange, Free |
| Sierra Leone | Orange |
| Uganda | MTN, Airtel |
| Zambia | MTN, Airtel, Zamtel |

Operators open, close and change their limits: the live list, with limits and decimals per operator, is in
[Supported countries](https://docs.kemypay.com/supported-countries/mobile-money) and `GET /v1/mobile-money/countries`.

## Requirements

- Ruby 3.1 or newer. Nothing else: the library uses only the standard library (`net/http`, `openssl`, `json`).
- A KemyPay business account. Test mode works right away; live payments need a business verified by our team.

## Install

```bash
bundle add kemypay
```

(or `gem install kemypay`). Get your keys in **Developers → API keys** of your KemyPay space. Every key comes as a pair:

| Key | Where | Used by |
|---|---|---|
| `sk_test_…` / `sk_live_…` | **Your server only** | this library |
| `pk_test_…` / `pk_live_…` | Web page, mobile app | kemypay.js and the mobile SDKs |

Test keys (`sk_test_…`) work from any IP address, your laptop included. With the IP allowlist turned on, your live
secret key works only from the public IP addresses of your servers. Keep it in an environment variable or Rails
credentials, never in your code.

## Quick start

```ruby
require "kemypay"

kemypay = Kemypay::Client.new(ENV.fetch("KEMYPAY_SECRET_KEY")) # sk_test_… → test mode, sk_live_… → live
```

Create the client once and reuse it: it is immutable and thread-safe (Puma, Sidekiq).

### 1. Payment sessions (crypto and mobile money)

A payment session fixes the amount, the currency and your reference, then lets the customer pay **by crypto or mobile
money**, for 15 minutes. By default it offers both; send `methods` to offer only one.

```ruby
session = kemypay.payment_sessions.create(
  amount: "49.00",                                # a string in the unit of the currency, never a number
  currency: "USD",
  reference: "order-1042",                        # your order id: makes the call idempotent
  description: "Acme Pro, 1 year",                # shown to the customer
  return_url: "https://acmeshop.example/orders/1042/thanks",
  cancel_url: "https://acmeshop.example/cart",
  metadata: { order_id: "1042" }                  # returned in the API and the webhooks, never shown
  # methods: ["crypto"],                          # leave out for crypto AND mobile money
)

session.id               # "6f1c0c3e-8f0a-4a57-9a0e-1f4c3b2a9d10"
session.payment_methods  # ["crypto", "mobile_money"] (the API field "methods")
session.expires_at       # "2026-12-22T10:20:00+00:00"
```

Then either:

- **Hosted page** (nothing to build): `redirect_to session.url, allow_other_host: true`. Add `&lang=fr` for another
  language.
- **Your own page**: send **only** `session.client_secret` to the page, and let
  [kemypay.js](https://docs.kemypay.com/guides/kemypay-js) show crypto (address, exact amount, QR code) and mobile
  money with your publishable key.

```ruby
# Safety net next to the webhook: read the session with your secret key, never trust the browser alone
session = kemypay.payment_sessions.retrieve(session_id)
if session.completed? && session.payment&.fully_paid?
  # deliver the order (once)
end

kemypay.payment_sessions.cancel(session_id) # only an open session
```

`payment.method_name` is `crypto` or `mobile_money`. For crypto, `payment.crypto_status` is `paid` or `paid_over`
when the full amount arrived; `wrong_amount` (less than asked) and `paid_late` also complete the session, and
`fully_paid?` returns `false` for them: decide yourself what to deliver. Guide:
[Accept a payment](https://docs.kemypay.com/guides/checkout/accept-a-payment).

### 2. Crypto payments

Direct crypto payments, without a session: you choose the crypto and the network, you get the address and the exact
amount.

```ruby
# The pairs open for your key right now: the only source of truth
kemypay.crypto_assets.list.each do |asset|
  puts "#{asset.pair} #{asset.name} (#{asset.decimals} decimals)" # USDT:TRON Tether USD (TRC-20) (6 decimals)
end

payment = kemypay.crypto_payments.create(
  amount: "25.00",                          # in the crypto, as a string: never wei / sun / satoshi
  currency: "USDT",
  network: "TRON",
  order_id: "order-2026-12-20-0001",        # idempotent, used forever
  expires_in_minutes: 30,                   # an integer, 5 to 1440
  underpaid_tolerance_percent: "0.5"        # a string, "0" to "5"
)

payment.address        # where the customer sends the money
payment.amount_to_pay  # "26.000000" = amount + network fee (paid by the customer)
payment.memo           # TON only: ALWAYS show it, a transfer without it cannot be matched
payment.checkout_url   # or send the customer to the hosted page

payment = kemypay.crypto_payments.retrieve(payment.id) # with #transfers and #history
payment.paid?          # true for "paid" and "paid_over"

kemypay.crypto_payments.cancel(payment.id) # only while nothing was received
```

Guides: [Create a crypto payment](https://docs.kemypay.com/guides/crypto/create-payment) and
[statuses](https://docs.kemypay.com/guides/crypto/statuses).

### 3. Mobile money

```ruby
# Ask the customer to pay from their phone; the result arrives by webhook
collection = kemypay.mobile_money_collections.create(
  service: "019a8f2e-4c1b-7d3a-9e55-2b6f0c1d8a47", # your service code
  amount: "1000",                                  # a string; respect the operator decimals
  currency: "XAF",
  phone_number: "237670000789",                    # with the country code
  reference: "order-2026-10-29-0001"               # the same request again returns the same payment
)
collection.status      # "processing" (or "pending")

collection = kemypay.mobile_money_collections.retrieve(collection.code)
collection.net_amount  # credited to the balance of the service once completed

# A payment page to share (WhatsApp, SMS, email): fixed amount, paid once, valid 24 hours
link = kemypay.mobile_money_payment_links.create(
  service: "019a8f2e-4c1b-7d3a-9e55-2b6f0c1d8a47",
  amount: "5000",
  currency: "XAF",
  description: "Order 1042: 2 pairs of shoes"
)
puts link.url

kemypay.mobile_money_payment_links.disable(link.code)
```

Guides: [Collections](https://docs.kemypay.com/guides/collections),
[Payment links](https://docs.kemypay.com/guides/payment-links).

## The checkout example

[`examples/checkout`](examples/checkout) is a complete one-product shop, **Acme Shop**, in plain Ruby: WEBrick, no
framework, no database. It runs in test mode.

**What it does**

1. `server.rb` sets the price **on the server** (`9.00 USD`, or `5000 XAF` as a second example) and creates a
   payment session with your secret key.
2. The page gets only the session's `client_secret` and your publishable key, and lets the customer pay with
   [kemypay.js](https://docs.kemypay.com/guides/kemypay-js): **crypto first** (network, exact amount, address, QR code,
   live status), or **mobile money** (country, operator, phone number, approval on the phone). Or it sends the customer
   to the KemyPay hosted page.
3. The signed `payment_session.completed` webhook marks the order paid, **once** (a repeated delivery is ignored, a
   forged one is refused with 400). The thank-you page asks the server, never the browser.

**Run it**

```bash
cd examples/checkout
bundle install
cp .env.example .env          # paste sk_test_…, pk_test_… and (step 4 of its README) whsec_…
bundle exec ruby server.rb
```

Open [http://localhost:4242](http://localhost:4242), click **Pay now**, then **Show the payment address**. Step by
step, with test phone numbers and webhooks through a tunnel: [examples/checkout/README.md](examples/checkout/README.md).

**Your page, built with kemypay.js** (desktop and phone):

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/example-crypto.png" alt="Acme Shop example: USDT on Tron, exact amount, address and QR code" width="720"></p>
<p align="center"><sub>Crypto: the customer picks a network and a crypto, and gets the exact amount, the address and a QR code. The page follows the payment by itself.</sub></p>

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/example-crypto-mobile.png" alt="The same crypto step on a phone" width="300"></p>
<p align="center"><sub>The same step on a phone (390 px).</sub></p>

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/example-mobile-money.png" alt="Acme Shop example: mobile money with country, operator and phone number" width="720"></p>
<p align="center"><sub>Mobile money, here in XAF: country, operator, phone number. The customer approves on their phone.</sub></p>

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/example-thanks.png" alt="Thank-you page: the order is paid" width="720"></p>
<p align="center"><sub>The thank-you page: the order is confirmed by your server (webhook, and the API as a safety net), never by the browser.</sub></p>

**Or the KemyPay hosted page** (`redirect_to session.url`), with nothing to build:

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/hosted-page-crypto.png" alt="Hosted page, crypto step: USDT on Tron, QR code and countdown" width="720"></p>
<p align="center"><sub>Crypto on the hosted page: exact amount, address, QR code, countdown and live status.</sub></p>

<p align="center"><img src="https://raw.githubusercontent.com/Kemypay/kemypay-ruby/main/docs/screenshots/hosted-page-mobile-money.png" alt="Hosted page, mobile money step: choose your country" width="720"></p>
<p align="center"><sub>Mobile money on the hosted page: the customer picks their country and operator, then approves on their phone.</sub></p>

<sub>Screenshots taken in test mode. The example screenshots use a local stand-in for the API; the address and QR code shown are not real ones.</sub>

## Rails

Most Ruby merchants run Rails. Three files are enough.

**1. An initializer**: one client for the whole app (immutable, thread-safe).

```ruby
# config/initializers/kemypay.rb
KEMYPAY = Kemypay::Client.new(Rails.application.credentials.dig(:kemypay, :secret_key))
```

Store `secret_key` (`sk_…`), `publishable_key` (`pk_…`) and `webhook_secret` (`whsec_…`) with
`bin/rails credentials:edit` under a `kemypay:` key, or read them from `ENV`.

**2. A checkout controller**: the amount comes from your database, never from the browser.

```ruby
# app/controllers/checkouts_controller.rb
class CheckoutsController < ApplicationController
  def create
    order = current_user.orders.find(params[:order_id])
    session = KEMYPAY.payment_sessions.create(
      amount: order.total.to_s("F"),   # a BigDecimal column → "49.0", a decimal string; never a Float
      currency: "USD",
      reference: "order-#{order.id}",  # a double click returns the same session
      return_url: order_url(order),
      cancel_url: cart_url,
      metadata: { order_id: order.id.to_s }
    )
    order.update!(kemypay_session_id: session.id)

    # Hosted page…
    redirect_to session.url, allow_other_host: true
    # …or your own page with kemypay.js:
    # render json: { client_secret: session.client_secret,
    #                publishable_key: Kemypay::PublishableKey.check(Rails.application.credentials.dig(:kemypay, :publishable_key)) }
  rescue Kemypay::InvalidRequestError => e
    redirect_to cart_path, alert: e.field_errors.values.first || e.message
  end
end
```

**3. A webhook route**: verified on the raw body, each event processed once, slow work in a job.

```ruby
# config/routes.rb
post "/webhooks/kemypay", to: "kemypay_webhooks#create"

# app/controllers/kemypay_webhooks_controller.rb
class KemypayWebhooksController < ActionController::API # no CSRF token, no session
  def create
    event = Kemypay::Webhook.construct_event(
      request.raw_post,                               # the RAW body, never params.to_json
      request.headers[Kemypay::Webhook::SIGNATURE_HEADER],
      Rails.application.credentials.dig(:kemypay, :webhook_secret)
    )
    # A unique index on processed_webhook_events.event_id makes a repeated delivery a no-op
    if ProcessedWebhookEvent.insert_all([{ event_id: event.id, created_at: Time.current }],
                                        unique_by: :event_id).any?
      KemypayEventJob.perform_later(event.to_h) # answer 2xx fast, do the work in a job
    end
    head :ok
  rescue Kemypay::SignatureVerificationError, Kemypay::UnexpectedValueError
    head :bad_request
  end
end

# app/jobs/kemypay_event_job.rb
class KemypayEventJob < ApplicationJob
  def perform(raw_event)
    event = Kemypay::Event.construct_from(raw_event)
    return unless event.type == "payment_session.completed"
    return if Rails.env.production? && !event.live? # never ship a real order on a test event

    session = event.payment_session
    order = Order.find_by(kemypay_session_id: session.id) or return
    order.mark_paid! if session.payment&.fully_paid? # wrong_amount / paid_late: decide yourself
  end
end
```

## Webhooks

KemyPay `POST`s a signed event when a payment moves: `payment_session.*`, `crypto.payment.*`,
`mobile_money.collection.*`. One line verifies the signature (HMAC-SHA256, constant-time comparison) and the age of
the delivery (5 minutes), then gives you a typed event:

```ruby
begin
  event = Kemypay::Webhook.construct_event(raw_body, signature_header, ENV.fetch("KEMYPAY_WEBHOOK_SECRET"))
rescue Kemypay::SignatureVerificationError, Kemypay::UnexpectedValueError
  return [400, {}, []] # wrong secret, changed body, or replayed delivery
end

# The same event id on every retry: process each event once, answer 2xx fast
unless already_processed?(event.id)
  case event.type
  when "payment_session.completed"
    session = event.payment_session          # session.reference, session.metadata, session.payment.method_name…
  when "crypto.payment.paid", "crypto.payment.paid_over"
    payment = event.crypto_payment           # payment.order_id, payment.amount_received, event.data["object_version"]…
  when "mobile_money.collection.completed"
    collection = event.mobile_money_collection
  end
end
```

- **Check `event.live?`** before delivering a real order: never deliver on a `test` event.
- The header is `X-KemyPay-Signature` (`Kemypay::Webhook::SIGNATURE_HEADER`; in a Rack env:
  `env["HTTP_X_KEMYPAY_SIGNATURE"]`, `Kemypay::Webhook::RACK_HEADER`).
- The secret is the signing secret of the endpoint (**Developers → Webhooks**), or the `webhook_secret` of your mobile
  money service for its own webhooks.
- Read the **raw** body: `request.raw_post` in Rails, `request.body.read` in Rack / Sinatra.
- In your tests, `Kemypay::Webhook.generate_test_header(payload, secret)` builds a valid header.

Guides: [Webhooks](https://docs.kemypay.com/guides/webhooks), [Crypto webhooks](https://docs.kemypay.com/guides/crypto/webhooks).

## Errors

Every failed call raises a `Kemypay::APIError` with a **stable code** (match on it, never on the message):

```ruby
begin
  session = kemypay.payment_sessions.create(params)
rescue Kemypay::IdempotencyError => e
  # this reference was already used with a different body: e.details["payment_session"]
rescue Kemypay::InvalidRequestError => e
  errors = e.field_errors           # VALIDATION_ERROR: { "amount" => "…" }, ready for your form
rescue Kemypay::RateLimitError => e
  sleep(e.retry_after || 5)
rescue Kemypay::APIConnectionError
  # no answer: send the same request again, with the same reference
rescue Kemypay::APIError => e
  Rails.logger.error("#{e.code} (HTTP #{e.http_status}, request #{e.request_id}): #{e.message}")
end
```

| Error class | HTTP | Typical codes | What to do |
|---|---|---|---|
| `AuthenticationError` | 401 | `AUTHENTICATION_REQUIRED`, `AUTHENTICATION_FAILED`, `PUBLISHABLE_KEY_NOT_ALLOWED` | Check the key and its mode (test or live) |
| `PermissionError` | 403 | `IP_NOT_ALLOWED`, `BUSINESS_ACCOUNT_REQUIRED`, `BUSINESS_NOT_VERIFIED`, `FORBIDDEN`, `ACCOUNT_RESTRICTED` | Add your server IP, use your business keys, wait for the review |
| `NotFoundError` | 404 | `RESOURCE_NOT_FOUND` | Check the id and the key mode |
| `IdempotencyError` | 409 | `IDEMPOTENCY_CONFLICT` | Same body to get the first result, or a new reference |
| `InvalidRequestError` | 400, 409, 422 | `VALIDATION_ERROR`, `PAYMENT_SESSION_CLOSED`, `COUNTRY_NOT_SUPPORTED` | Read `field_errors` / `details` |
| `RateLimitError` | 429 | `RATE_LIMIT_EXCEEDED` | Wait `retry_after` seconds |
| `APIConnectionError` | 0 | `NETWORK_ERROR`, `TIMEOUT` | Retry; for a create, with the same reference |
| `APIError` | 5xx | `OPERATION_FAILED`, `PRICE_UNAVAILABLE`, `INTERNAL_ERROR`, `API_ERROR` | Try again later, or offer another operator |

Every API error gives `code`, `message`, `details`, `http_status` and `request_id` (the `X-Request-ID` of the
answer): quote it when you write to [hi@kemypay.com](mailto:hi@kemypay.com). Wrong arguments (a Float amount, a
publishable key on the server, an empty id) raise `Kemypay::InvalidArgumentError` before any call. Rescue
`Kemypay::Error` to handle everything the library raises.

All codes: [Errors](https://docs.kemypay.com/guides/errors).

## Retries and idempotency

- **Reads (GET) are retried for you** after a network error, a timeout, a 5xx answer or a 429, up to `max_retries`
  times (default 2), waiting 0.5 s, 1 s, 2 s… capped by `max_retry_delay` (default 8 s). A 429 waits the
  `retry_after` sent by the API; if that is longer than `max_retry_delay`, the `RateLimitError` is raised at once.
- **Writes (POST) are never retried automatically**, so nothing is ever sent twice behind your back. They are safe to
  retry yourself: `reference` (payment sessions, mobile money) and `order_id` (crypto) make creation idempotent. The
  same request again returns the **same object** with HTTP 200 instead of 201:

```ruby
session = kemypay.payment_sessions.create(params)
session.last_response.replay? # true: an existing session, returned again
```

- Each attempt carries a new `X-Request-ID`. Pass your own to follow a call end to end (it is then sent on every
  attempt): `kemypay.payment_sessions.retrieve(id, request_id: "checkout-1042-a")` (8 to 64 letters, digits, `-`, `_`).

## Objects and raw data

Every answer becomes a frozen object with readers named like the API fields, and keeps the raw hash:

```ruby
payment.amount_to_pay          # typed reader
payment["amount_to_pay"]       # raw field, also for fields added after this version
payment.to_h                   # the object exactly as the API sent it (frozen, string keys)
payment.to_json                # the same JSON
payment.last_response.request_id
```

Amounts and dates stay **strings**, exactly as sent by the API (`"26.000000"`, `"2026-12-20T10:30:00+00:00"`): no
Float, no lost decimal. Use `BigDecimal(payment.amount_to_pay)` for arithmetic. Two readers are renamed because Ruby
already uses the name: `PaymentSession#payment_methods` (API field `methods`) and `PaymentSessionPayment#method_name`
(API field `method`).

## Lists and pagination

```ruby
# Page numbers: payment sessions, mobile money payments, payment links
page = kemypay.payment_sessions.list(status: "completed", limit: 50, page: 1)
page.each { |session| … }
page.total; page.more?; page.next_page

# Cursor: crypto payments
page = kemypay.crypto_payments.list(status: "paid", limit: 100)
following = kemypay.crypto_payments.list(status: "paid", limit: 100, cursor: page.next_cursor)

# Or every crypto payment, page after page (one call per page, only when you reach it)
kemypay.crypto_payments.each_payment(status: "paid") { |payment| … }
kemypay.crypto_payments.each_payment(status: "paid").lazy.first(10)
```

## Configuration

```ruby
kemypay = Kemypay::Client.new(
  ENV.fetch("KEMYPAY_SECRET_KEY"),
  timeout: 30,          # seconds to read an answer (built-in client)
  open_timeout: 10,     # seconds to connect (built-in client)
  max_retries: 2,       # retries of a read after a network error, 5xx or 429 (0 to 10)
  max_retry_delay: 8    # longest wait between two retries, in seconds
)
```

| Option | Default | |
|---|---|---|
| `api_base` | `https://api.kemypay.com/v1` | `https://` only (`http://localhost` accepted for local tests) |
| `timeout` / `open_timeout` | `30` / `10` | Built-in client only |
| `max_retries` / `max_retry_delay` | `2` / `8` | See [Retries](#retries-and-idempotency) |
| `http_client` | `Kemypay::NetHttpClient` | Any object with `call(Kemypay::HttpRequest) → Kemypay::HttpResponse` |

`kemypay.mode` is `"test"` or `"live"`, from the key. The built-in client verifies TLS certificates and never follows
redirects. Your own client (Faraday, HTTPX…) receives `request.http_method`, `url`, `headers`, `body`, returns
`Kemypay::HttpResponse.new(status:, headers:, body:)` (header names in lower case), and raises
`Kemypay::NetworkError` (`timeout: true` for a timeout) when no answer came back.

## Test mode

Use your `sk_test_` key (and `pk_test_` in the page): payments, sessions and webhooks behave like live, **without real
money**, and the hosted page shows a "Test mode" banner.

- **Crypto** test payments run on public test networks (Tron Nile, Base Sepolia…) with free test coins: real delays,
  real events. `crypto_assets.list` gives the test network of each pair in `testnet`.
- **Mobile money** is simulated: the last 3 digits of the phone number choose the result (`789` paid, `049`
  insufficient balance, `129` pending about 60 seconds then paid…). See [Test mode](https://docs.kemypay.com/test-mode).
- **Webhooks without paying**: `POST /v1/webhooks/{code}/test-event` with `{"event": "payment_session.completed"}`
  sends a signed test event to your endpoint.

## Going live

1. Your business is verified by our team; live crypto is opened for your account on request
   ([hi@kemypay.com](mailto:hi@kemypay.com)).
2. Live keys: `sk_live_…` on your server (turn on the IP allowlist with your servers' IP addresses), `pk_live_…` in
   your page.
3. Your `https://` domains in the allowed domains of the live publishable key (if you use kemypay.js).
4. A live webhook endpoint (`payment_session.*`, and `crypto.payment.*` or `mobile_money.collection.*` if you use them)
   and its `whsec_…` on your server. Check `event.live?` before delivering.
5. Orders fulfilled from the webhook, once per event `id`, never from a redirect alone.

Full checklist: [Go live](https://docs.kemypay.com/guides/checkout/go-live).

## Security

- **The secret key stays on your server.** This library refuses a publishable key (`pk_…`), and
  `Kemypay::PublishableKey.check(key)` refuses a secret key before you send a key to a page or an app.
- **The amount comes from your database**, never from the browser.
- **Confirm payments on the server** (webhook + `retrieve`), never from a redirect alone.
- **Verify every webhook** on the raw body; process each event `id` once.
- Error messages and `inspect` never show a key or a webhook secret (they are masked if the API ever echoes one).

## API coverage

| Service | Methods | API |
|---|---|---|
| `payment_sessions` | `create`, `retrieve`, `cancel`, `list` | `/payment-sessions` |
| `crypto_assets` | `list` | `/crypto/assets` |
| `crypto_payments` | `create`, `retrieve`, `cancel`, `list`, `each_payment` | `/crypto/payments` |
| `mobile_money_collections` | `create`, `retrieve`, `list` | `/mobile-money/collections` |
| `mobile_money_payment_links` | `create`, `retrieve`, `disable`, `list` | `/mobile-money/payment-links` |
| `Kemypay::Webhook` | `construct_event`, `verify_signature`, `compute_signature`, `generate_test_header` | signed events |

The browser endpoints (`/public/payment-sessions/…`, publishable key) are covered by kemypay.js.

## Development

```bash
bundle install
bundle exec rake          # Minitest (no network call, no real key) + RuboCop
rbs -I sig validate       # RBS signatures
```

## Support

- Documentation: [docs.kemypay.com](https://docs.kemypay.com)
- Email: [hi@kemypay.com](mailto:hi@kemypay.com), with the request id of the call (`e.request_id`).

## License

MIT, © Kemite Group, LLC. See [LICENSE](LICENSE).
