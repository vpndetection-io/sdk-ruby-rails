# [<img src="https://s3.vpndetection.io/vpndetection-public/brand/mark.svg" alt="VPNDetection" height="28"/>](https://vpndetection.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails) VPNDetection Rails Middleware

[![Gem](https://img.shields.io/gem/v/vpndetection-rails.svg)](https://rubygems.org/gems/vpndetection-rails)
[![license](https://img.shields.io/github/license/vpndetection-io/sdk-ruby-rails.svg)](LICENSE)

Rack middleware for Rails that looks each visitor up for a VPN, Tor or a proxy, so a controller can ask before it saves anything. This is [VPNDetection](https://vpndetection.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails)'s own gem, and it runs in Sinatra or any other Rack app too.

## Getting Started

```bash
bundle add vpndetection-rails
```

You need Rails 6.1 and Ruby 3.3, or newer, and libcurl on the machine, which the `Dockerfile` that `rails new` writes already installs. Then make [an API key](https://app.vpndetection.io/auth/signup?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails), which is free and takes no card, and give it to your application:

```ruby
# config/application.rb, inside the Application class
config.vpndetection = { api_key: ENV["VPNDETECTION_API_KEY"] }
```

That line can also go in `config/environments/production.rb`, or in a file of its own under `config/initializers`, written there as `Rails.application.config.vpndetection = { ... }`. All three can read the key from `Rails.application.credentials` as well.

On an auction site, sellers sometimes drive up the price of their own lot, from a second account and through a VPN. This controller has such a bidder confirm a phone number before the bid counts:

```ruby
class BidsController < ApplicationController
  def create
    outcome = outcome_for_bidder
    return redirect_to(phone_check_path) if outcome == "ask"

    bid = Bid.create!(lot_id: params[:lot_id], amount: params[:amount], checked: outcome != "record")
    redirect_to lot_path(bid.lot_id)
  end

  private

  def outcome_for_bidder
    found = VPNDetection::Rails.lookup(request)
    return "record" if found.nil? # a request you told it to skip

    if found.error
      logger.error "bid not checked: #{found.error.kind}"
      return "record"
    end
    return "allow" if found.result.relay?
    return "ask" if found.result.tor? || found.result.vpn?

    "allow"
  end
end
```

Keep the two early returns. Once your quota is used, `found.result` is `nil`, and a controller that calls `found.result.vpn?` straight away gives every bidder a 500. `relay?` comes before the rest for people on iCloud Private Relay, many of whom don't know that they have it. A free key also tells you the country (`found.result.location["country"]`) and the network (`found.result.asn["name"]`). How to read the rest is on [the Ruby gem's page](https://docs.vpndetection.io/sdks/ruby?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails).

On your own machine you are `127.0.0.1`, which is answered on the spot and flags nobody. An integration test can come from anywhere, and this one makes a real lookup:

```ruby
test "a bidder on a VPN confirms a phone number" do
  post bids_path, params: { lot_id: 7, amount: 40 }, env: { "REMOTE_ADDR" => "138.199.7.162" } # Proton VPN, Amsterdam
  assert_redirected_to phone_check_path
end
```

## Whoever reaches Puma directly can lie to it

The middleware usually looks up `request.remote_ip`. Rails takes it from headers, and it believes them from anyone. **With nothing in front of Puma, a bidder sends `X-Forwarded-For: 1.1.1.1` and that is who you check.** So find your own setup in this table first:

| In front of Puma | Who gets looked up | What to do |
| --- | --- | --- |
| Thruster or Kamal, as `rails new` sets them up | the visitor | nothing |
| nginx | the visitor, until one of them sends a `Forwarded` header | set the two headers below |
| a CDN, then nginx or Kamal | the CDN, for every visitor | add its ranges to `trusted_proxies` |
| nothing | whoever the visitor claims to be | `ip_selector: ->(request) { request.ip }` |

If your proxy includes a port in `X-Forwarded-For`, Rails before 8.1 skips that entry, so `request.remote_ip` can be the proxy itself. The middleware takes the port off and asks Rails again with your list of trusted proxies. Your controller still sees the original `request.remote_ip`. If `Client-IP` and `X-Forwarded-For` disagree, Rails can raise `IpSpoofAttackError` with or without the port, so have your proxy set one header and clear the other.

For nginx:

```nginx
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header Forwarded "";
```

Rails 8.1 reads `Forwarded` before the other one, and nginx hands on whatever a visitor wrote there. Up to 8.1.4 that was the address it believed. Since 8.1.4.1 it raises an `IpSpoofAttackError`, and that visitor gets a 500. If you can't change the proxy, as with a cloud load balancer, `Rack::Request.forwarded_priority = [:x_forwarded]` in `config/application.rb` has the same effect as the second line.

For a CDN, with one entry for each range that [Cloudflare](https://www.cloudflare.com/ips/) or yours publishes:

```ruby
cdn = ["173.245.48.0/20", "2400:cb00::/32"].map { |range| IPAddr.new(range) }
config.action_dispatch.trusted_proxies = ActionDispatch::RemoteIp::TRUSTED_PROXIES + cdn
```

Your list replaces the one Rails has, which is why the old one is added back. If Kamal handles the certificate (`ssl: true`), it drops the CDN's header until you set `forward_headers: true` under `proxy`.

`VPNDetection::Rails.header_ip_selector("CF-Connecting-IP")` as the `ip_selector` reads the CDN's own header, and `xff_ip_selector(1)` counts one proxy from the right. Both take anybody's word, so use them only where no visitor can get around the proxy. An `ip_selector` changes this check alone. `request.remote_ip` stays as it was, and Rails' `rate_limit` counts by it.

To be sure, log `found.ip` for an hour of real traffic. The gem warns you once of an address that is private and so flags nobody, once of a `Forwarded` that got past your proxy, once of a header from someone who reached Puma directly, and once of a public address left of the one looked up, as a CDN leaves it. A visitor can cause that last one too, and Kamal with `ssl: true` and no `forward_headers` drops what it would be read from. All four go to standard error and not to your Rails log.

## Turn Tor away before Rails starts

If you would never take a bid over Tor, say so in the options, and those visitors get a `403` without reaching a controller:

```ruby
config.vpndetection = {
  api_key: ENV["VPNDETECTION_API_KEY"],
  block_condition: { is_tor: true },
  on_blocked: ->(request, found) {
    Rails.logger.info "refused #{found.ip} on #{request.path}"
    [403, { "content-type" => "text/html; charset=utf-8" }, [Rails.public_path.join("no-tor.html").read]]
  },
}
```

Put the page in place first, since a missing `public/no-tor.html` turns the refusal into a 500. Without `on_blocked` the answer is a line of JSON and your log has no trace of the request, since Rails' logger sits further down. These are other conditions you may want:

| Condition | Refuses |
| --- | --- |
| `[{ is_tor: true }, { is_vpn: true }]` | either of them |
| `{ asn: { asn: 9009 } }` | everybody on one network, by its number |
| `{ vpn: { provider: %w[nordvpn protonvpn] } }` | two VPN services, on [a plan that names them](https://vpndetection.io/pricing?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails) |
| `{ user_agent: { agent: "Googlebot", verdict: "spoofed" } }` | whoever only says they are Googlebot, with [`allow_bots`](#leave-the-lots-open-to-googlebot) on |

A value is a string, a number or `true`. A symbol such as `:NL` counts as its name, a range such as `1..5` covers a number, and a value that could never match, a regular expression say, stops Rails at boot. There is no way to write an exception, because `false` is ignored: `{ is_hosting: true, is_relay: false }` refuses many people on a privacy relay. Put that kind of rule in the controller, relay first. [Block VPN and Tor traffic](https://docs.vpndetection.io/get-started/web-apps?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails) goes through the rest.

## Look up bidders, not everyone who browses

Until you say otherwise, each new address that opens a page is a lookup. This leaves only the requests that change something:

```ruby
skip: ->(request) { request.get? || request.head? }
```

The middleware runs before the session is loaded, so `skip` can go by a path or a method but not by `current_user`. A skipped request has no answer, and no condition applies to it. Skip the paths where payment providers send you webhooks too, if you refuse servers. Files in `public/` cost nothing, since Rails serves them before the middleware is reached.

## Leave the lots open to Googlebot

Google crawls from servers, so a rule on `is_hosting` keeps it out. With `allow_bots: true` a crawler's `User-Agent` is sent with its address, and a request whose answer says `verified` gets in whatever you refuse. Your plan has to answer `user_agent` for that. If it doesn't, Googlebot is refused like any other server, and a warning tells you.

An address gets four different crawler `User-Agent`s looked up in an hour, so inventing one per request can't drain your quota. A fifth isn't sent, nor is one that names its crawler only after the first 1,024 bytes, so the `spoofed` condition can't refuse either one. `found.agent_withheld?` is `true` then, which lets your controller tell that apart from a plan with no verdict.

## The day no answer comes

A slow network, a used-up quota or a key that somebody rotated all end the same way: the bid goes through, your condition isn't tried, and `found.error` says what happened. `fail_closed: true` refuses everybody for as long as it lasts, on every page. If a single action can't go without an answer, [refuse in its controller](https://docs.vpndetection.io/get-started/production?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails).

With a wrong key everybody walks in, Tor included. The gem writes `unauthorized`, `forbidden` and a used-up quota to your log at error level, and warns of a `network`, `server_error` or `rate_limited` failure through `on_warn`, each at most once a minute. A `base_url` that answers a lookup with a 404 is not our API, so no request is being checked: the log says `a lookup raised bad_request with status 404` at error level. It warns at boot when there is no key at all. Keep the `logger.error` above, and have `unauthorized` and `quota_exceeded` wake somebody.

## What it adds to a request

A new address costs one lookup, for which a visitor waits 2.5 seconds at the longest, without a second try. For the next hour that Puma worker remembers it, so four workers may ask four times. A site with millions of visitors a day is better off with [a file on its own server](https://docs.vpndetection.io/get-started/api-or-database?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails).

Don't let your app look anything up while it boots. When Puma runs several workers it loads Rails once and forks, and a libcurl that was used before the fork no longer works after it. No request is checked from then on: each goes through, or is refused under `fail_closed`, and your log says why. The middleware itself waits for the first visitor. If your app has to look something up at boot, on Linux call `Ethon::Curl.allow_handles_after_fork!` in each worker's boot hook.

## Without Rails

```ruby
# config.ru
require "vpndetection/rails"

use VPNDetection::Rails::Middleware, api_key: ENV["VPNDETECTION_API_KEY"]
run MyApp
```

The options are the same, and `VPNDetection::Rails.lookup(env)` has the answer. Here the address is Rack's `request.ip`, which believes no header from a visitor who connects directly. Rack 3 prefers `Forwarded` as well, so behind nginx clear it as above.

## Options

| Option | Default | |
| --- | --- | --- |
| `api_key` | | your key |
| `block_condition` | none | whom to refuse |
| `on_blocked` | a JSON `403` | what they get, as a Rack response |
| `skip` | nothing | requests to leave alone |
| `ip_selector` | `request.remote_ip` | whose address to look up |
| `allow_bots` | `false` | let verified crawlers past the condition |
| `fail_closed` | `false` | refuse when there is no answer |
| `timeout`, `retries` | `2.5`, `0` | how long a visitor waits, in seconds |
| `client` | made from the key | a [`VPNDetection::Client`](https://docs.vpndetection.io/sdks/ruby?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails) of yours, with its own `timeout` |
| `logger` | `Rails.logger` | where a used-up quota, a refused key and a 404 from a wrong `base_url` are logged |
| `on_warn` | standard error | `->(message) { Rails.logger.warn(message) }` puts warnings in your log |
| `on_missing_field` | `:warn` | `:ignore`, or `:raise` when a condition names a field your plan leaves out |
| `enabled` | `true` | `config.vpndetection[:enabled] = false` in `config/environments/test.rb` leaves the middleware out |

A misspelled option starts all the same, with a warning that names the nearest one. `{ is_vpn: false }` and other conditions that would match everybody stop Rails at boot.

## Fields that are nil

Nobody checked a field that is `nil`, since your plan leaves it out. A condition on such a flag never matches, and one warning tells you so. The same goes for a detail your plan leaves out of an object it has, as with `vpn.confidence` ([which plan has what](https://docs.vpndetection.io/get-started/plans-and-fields?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails#a-missing-field-is-not-false)).

```ruby
found.result.is_hosting # nil on a free key
found.result.hosting?   # false on a free key, even for a server
```

## Other Libraries

There are official VPNDetection client libraries available for many languages including PHP, Python, Go, Java, Ruby, and many popular frameworks such as Django, Rails, and Laravel. See our GitHub at https://github.com/vpndetection-io for more.

## About VPNDetection

VPN Detection API: Accurate anonymity detection identifying VPNs, residential proxies, hosting servers, Tor nodes, CDNs, relays and more.

[<picture><source media="(prefers-color-scheme: dark)" srcset="https://s3.vpndetection.io/vpndetection-public/brand/logo-dark.svg"><img src="https://s3.vpndetection.io/vpndetection-public/brand/logo.svg" alt="VPNDetection" height="40"/></picture>](https://vpndetection.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-ruby-rails)

## License

This project is licensed under the [MIT License](LICENSE).
