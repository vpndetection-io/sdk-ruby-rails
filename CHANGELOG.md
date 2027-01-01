# Changelog

What each release changed for you, newest first. Each line is a commit's summary, linked to its full description and diff. Releases before 2.0.4 are described by their release commits.

## 3.0.12 - 2027-01-01

### Fixes

- Look up the visitor when Rails receives an address with a port ([`185004b`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/185004b00bb75e64c623c983c6af7fe992cdd88a))
- Keep Rails' check for conflicting client addresses when a header includes a port ([`b1f59da`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/b1f59daa0f64554885a3900c1cfaad3a1f98e139))
- Require vpndetection 6.5.2 to keep keys out of Rails JSON and ignore empty alternatives in block rules ([`d52928b`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/d52928bdd8a62203b743e0a182045d677bdc285c))

## 3.0.11 - 2026-12-29

### Fixes

- Require vpndetection 6.5.1: a visitor's address with a port is looked up ([`c54496e`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/c54496e33ba99dcec6a4309814dd783d8220af72))

## 3.0.10 - 2026-12-28

### Features

- Require vpndetection 6.5.0: proxy details say how they matched, long batch lines fail alone ([`798764d`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/798764df8c15a490fb96e950b43228ae131a9abb))

## 3.0.9 - 2026-12-27

### Fixes

- Require vpndetection 6.4.1: a wrong base_url is logged, 4 more crawlers ([`65e720e`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/65e720ecee4adb41c07b4fe8ad5e3477c25822bc))

## 3.0.8 - 2026-12-26

### Features

- Require vpndetection 6.4.0: agent_withheld?, 8 more crawlers, a null in an object refused ([`4166bbd`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/4166bbd5aa1724e009869afafd0e67be415d320b))

### Fixes

- Rails before 8.1: say nothing of a Forwarded header Rails does not read ([`44f1015`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/44f1015d86b05dd65a07a0399fccf24ebbdb1489))
- Rails: keep logging to Rails.logger when logger is set to nil ([`a6f424c`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/a6f424c3e2cc21e5f5c3ddf38ae9965c997282c0))

## 3.0.7 - 2026-12-25

### Features

- Require vpndetection 6.3.0: lookup refuses text that is no IP address ([`59f4052`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/59f4052ee3b19a2e9f5484b08a9c6e96759cf7a3))

### Fixes

- Rails: keep the forged-header warnings with ip_selector set to nil ([`8a3ed83`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/8a3ed8396bb0d460f38542819c21bbc31dba56e1))

## 3.0.6 - 2026-12-24

### Features

- Require vpndetection 6.2.0: a refused key is logged, and a forked worker no longer answers 500 ([`bb6403e`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/bb6403e2fd6f2a9167f44c05d1ec674bcaa13f84))

### Fixes

- Rails: read config.vpndetection set in config/initializers ([`cb8b9fe`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/cb8b9fe7ecb155b2db0e3a812420c40779d77f45))
- Rails: warn when a CDN's edge is looked up in place of the visitor ([`b1c471f`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/b1c471f153aa48e065dafa59211ff967b7a860eb))

## 3.0.5 - 2026-12-23

### Fixes

- Require vpndetection 6.1.4: allow_bots remembers only a public address ([`20f8d33`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/20f8d338df19262c061bb2d13ac56afc08c4f2a2))

## 3.0.4 - 2026-12-22

### Fixes

- Require vpndetection 6.1.3: 72 more crawlers, and one warning for many private addresses ([`b07e575`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/b07e5754e34a98207e16b3656f3cb53328a4daee))

## 3.0.3 - 2026-12-08

### Fixes

- Warn of an option the middleware does not read, naming the nearest one ([`bd46a95`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/bd46a95a35f32d8d2b58907baf99a17b873f1f37))
- Require vpndetection 6.1.2: allow_bots sends 36 more crawlers' agents, and a misspelled option is warned of ([`c565bc9`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/c565bc97a87dec2d2bf8d782760d7b91fd9fea3c))

## 3.0.2 - 2026-12-07

### Fixes

- Require vpndetection 6.1.1: nil timeout and retries are the middleware's defaults, and a condition that cannot work is refused when built ([`a38a75f`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/a38a75f87dde72df535be5e40c62b9c0db62aaa9))
- Refuse an on_blocked that cannot be called where the middleware is built ([`3f7d78c`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/3f7d78cc970541a7665659b576b36982b5b529c3))

## 3.0.1 - 2026-12-05

### Features

- Require vpndetection 6.1.0: ISP Proxy IP, and a spent quota is logged ([`743c5cb`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/743c5cbf426ef42ada258479d3e949359e24e95f))

## 3.0.0 - 2026-11-29

### Breaking changes

- Require vpndetection 6.0.0: a capped lookup fails open, and the README says so ([`1fac032`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/1fac0327a398b918d10e9f8ecdc42b78318ef260))

### Features

- Log a capped lookup at error level, to Rails.logger in a Rails app ([`9b98eba`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/9b98ebac5f89db6d078cd214444e18308fe2ddeb))

## 2.2.8 - 2026-11-29

### Features

- Require vpndetection 5.24.0: a free key's answer without is_vpn reads ([`029cb93`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/029cb93c1a21e7608875fae0b834907297e64b09))

## 2.2.7 - 2026-11-28

### Fixes

- Require vpndetection 5.23.1: a timeout past 2147483 seconds is refused where it is set ([`b775278`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/b775278ca8b09e2571c04a4d707b8c289252e5c9))

## 2.2.6 - 2026-11-27

### Features

- Require vpndetection 5.23.0: a keyless answer without the AS's type reads ([`3ca8c27`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/3ca8c27a6af0f0f609cd15819b8bfdde34cf0a5d))

## 2.2.5 - 2026-11-26

### Fixes

- Require vpndetection 5.22.1: a condition on the verdict is no plan gap for a request that sent no agent ([`0aa132b`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/0aa132b958d43545f45514beb0b607d1f5d79cf1))

## 2.2.4 - 2026-11-26

### Features

- Require vpndetection 5.22.0: allow_bots sends only a crawler's User-Agent, at most four an address ([`6199f7e`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/6199f7ed39d18ed903fd2e54d96613cd2dfbddf8))

## 2.2.3 - 2026-11-25

### Fixes

- Require vpndetection 5.21.1: its README and doc comments name the Data plan ([`d4f4ec9`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/d4f4ec913a225a0556266d3d7bcfa50352fd6283))

## 2.2.2 - 2026-11-24

### Fixes

- Require vpndetection 5.21.0: a condition on a list member matches any element ([`f560377`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/f5603773348015dd59ac79a2c70b43c347ba2019))

## 2.2.1 - 2026-11-24

### Fixes

- Require vpndetection 5.20.1: a malformed first or last day is refused ([`490fc75`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/490fc75bdeececabad8154548dc9265073ce397d))

## 2.2.0 - 2026-11-23

### Features

- Require vpndetection 5.20.0: a lookup can send the request's user agent ([`e393ba4`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/e393ba4af0c52c4fe7004f58d2f0562872519061))
- allow_bots: let a crawler its operator vouches for through ([`f678c56`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/f678c563a528405cb17b5c64048ac6e46982dfe3))

## 2.1.27 - 2026-11-22

### Features

- Require vpndetection 5.19.0: is_bot and bot on every answer ([`cac67c2`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/cac67c275b48e9943e248ca76691453d8abdae22))

## 2.1.26 - 2026-11-21

### Fixes

- Require vpndetection 5.18.1: a client builds beside a bare Rails constant ([`b6097a1`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/b6097a18bbbb3a15883ea6b2400af6c5e18cc310))

## 2.1.25 - 2026-11-20

### Fixes

- Require vpndetection 5.18.0: the network, service, company and abuse members ([`72eb278`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/72eb278a5acf157dbe57be294f33398dee8b25bb))

## 2.1.24 - 2026-11-19

### Fixes

- Require vpndetection 5.17.1: re-pinned to spec 2026.11.18 ([`0438d66`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/0438d66a6d1632d81e677b6d80c02c8c30fb5048))

## 2.1.23 - 2026-11-18

### Fixes

- Require vpndetection 5.17.0: cap_reached past a paid plan's overage cap ([`3c6c0a5`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/3c6c0a56d87c59bdda590d99d01b61435b36a7a1))

## 2.1.22 - 2026-11-16

### Fixes

- Require vpndetection 5.16.0: the plan's name, and vocabulary values handed back ([`681d718`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/681d71880032b91d89ae24317e393ebb942bb085))

## 2.1.21 - 2026-11-14

### Fixes

- Require vpndetection 5.15.0: is_bogon on every answer, and provider_name beside each provider ([`6e82036`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/6e820369cc3c4581bf4e7dcaee1f532f28edffec))

## 2.1.20 - 2026-11-13

### Fixes

- Require vpndetection 5.14.2: a device poll ends at its deadline ([`76714de`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/76714decab7ce9a745cb3dc9cc7092a3aee3b244))

## 2.1.19 - 2026-11-11

### Fixes

- Require vpndetection 5.14.1: the free plan's daily trial, never a trial key ([`07ca9ec`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/07ca9ecc1fb33a9fe83d1bdcc052f171bdd995f6))

## 2.1.18 - 2026-11-11

### Features

- Require vpndetection 5.14.0: trial_expired on a trial key's answers ([`6c56750`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/6c56750151486ec502cb3d0505d61e6a0c35a7c9))

## 2.1.17 - 2026-11-11

### Fixes

- Require vpndetection 5.13.2: the Unlimited tier and its terms ([`ea0f875`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/ea0f8754fd9ac1768272797ddfdabbbe5d949555))

## 2.1.16 - 2026-11-11

### Fixes

- Require vpndetection 5.13.1: plainer words on lookups without a key ([`22ced05`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/22ced05153c83ecd6ceea58b49e4e47c4f1ed9fe))

## 2.1.15 - 2026-11-11

### Features

- Require vpndetection 5.13.0: a lookup without a key answers more ([`6cf819a`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/6cf819a0a50f94ab65200d167ee7eb64954e3bc4))

## 2.1.14 - 2026-11-08

### Features

- Require vpndetection 5.12.0: downloads take the build a webhook names ([`fcf2088`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/fcf208855c6ff65dc6c886d1ad6bddfe31617de1))

## 2.1.13 - 2026-11-03

### Fixes

- Require vpndetection 5.11.4: a bad concurrency is refused where it is set ([`8477c62`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/8477c621000159e536d755af8d36d843e1b2c6d9))

## 2.1.12 - 2026-10-31

### Fixes

- Require vpndetection 5.11.3: a bad retries is refused, a sample row is an object ([`8e1bd79`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/8e1bd79d521f5ab1ee04351272ffbbf115e4ad25))

## 2.1.11 - 2026-10-30

### Fixes

- Require vpndetection 5.11.2: a lowercase t or z in a date-time reads ([`9aa8e0b`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/9aa8e0bac5cdb46354391307c6286c904da7152a))

## 2.1.10 - 2026-10-28

### Fixes

- Warn when a forged Forwarded header can name the visitor ([`3b273ac`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/3b273ac014d43d3ca3b3ff9e90c406c4522809dc))

## 2.1.9 - 2026-10-26

### Fixes

- Require vpndetection 5.11.1: re-pinned to the 2026.10.25 spec ([`e77f6c7`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/e77f6c7ec5db78340a0ee0133fc710d057f46623))

## 2.1.8 - 2026-10-22

### Fixes

- Require vpndetection 5.11.0: a key trimmed, and oauth.register ([`bb3449b`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/bb3449b9fa21e28d0fc2cbef2ea6bed47efcdf58))

## 2.1.7 - 2026-10-21

### Fixes

- Require vpndetection 5.10.1, which reads a date only in its RFC 3339 form ([`9ea370f`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/9ea370fe212d62fbf3ef0d6237794d8696f5eaee))

## 2.1.6 - 2026-10-20

### Features

- Require vpndetection 5.10.0: lookup results carry location and asn ([`80b9e13`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/80b9e13cf7bdc721be73250d116acddb90dc5611))

## 2.1.5 - 2026-10-20

### Fixes

- Require vpndetection 5.9.1: a member of the wrong type or a null is refused ([`62f29dd`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/62f29ddf2bfa939dc861929c5974c6960b640998))

## 2.1.4 - 2026-10-19

### Fixes

- Require vpndetection 5.9.0: num_ports and num_proxies in the pubproxy detail ([`d394370`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/d394370123d1f7bf48e45edca9fa3478256683fc))

## 2.1.3 - 2026-10-18

### Fixes

- Require vpndetection 5.8.0: is_pubproxy and the pubproxy detail ([`c6ebc38`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/c6ebc382f401ebbf870313e163e48fcb78e06102))

## 2.1.2 - 2026-10-17

### Features

- Require vpndetection 5.7.0: OauthMetadata carries registration_endpoint ([`ad23c5f`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/ad23c5fa4ea2c97b1ace8a771822276c58821be3))

## 2.1.1 - 2026-10-16

### Fixes

- Require vpndetection 5.6.4: the spec re-pinned to 2026.10.15 ([`cce7eef`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/cce7eef498fe820554c59964a6874694832031bc))

## 2.1.0 - 2026-10-13

### Features

- Warn once when a visitor can choose the address Rails reports ([`d75b866`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/d75b86699ca99fc400c889f9fa85acb34fa55f45))

## 2.0.12 - 2026-10-10

### Fixes

- Require vpndetection 5.6.3: the spec re-pinned to 2026.10.09 ([`430c30c`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/430c30cb383a9b0b9fc5ec06901b356f417530c9))

## 2.0.11 - 2026-10-08

### Fixes

- Require vpndetection 5.6.2: every answer a call cannot read is retried ([`9153abc`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/9153abc13d8c14910a715aae79cf6394140b883a))

## 2.0.10 - 2026-10-06

### Fixes

- Require vpndetection 5.6.1: an unreadable 2xx is a retried server_error ([`662d9cf`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/662d9cfb202b44ad5cec087955e4a3b99cf1f282))

## 2.0.9 - 2026-10-05

### Features

- Require vpndetection 5.6.0: the authorization code sign-in ([`186991e`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/186991e65131f765fd49725e5ddb52dde4c5e841))

## 2.0.8 - 2026-10-04

### Fixes

- Require vpndetection 5.5.2, re-pinned to spec 2026.10.03 ([`8170372`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/81703725bbf17345674f205b320b52c9472d9570))

## 2.0.7 - 2026-09-29

### Fixes

- Require vpndetection 5.5.1: IPv4-mapped visitors are looked up, not waved through ([`230d068`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/230d06806702d85ea7dac79458d4e2772fb171fb))

## 2.0.6 - 2026-09-27

### Features

- Require vpndetection 5.5.0: OauthMetadata carries client_id_metadata_document_supported ([`cf94dec`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/cf94dece39a09200f6a97090eea2f1d0b89b7632))

## 2.0.5 - 2026-09-26

### Fixes

- Require vpndetection 5.4.3: concurrent lookups share one request ([`c5fbc52`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/c5fbc52613ecd7bb74beaed7f0a97f2a7bd133b6))

## 2.0.4 - 2026-09-24

### Fixes

- Raise the base floor to vpndetection 5.4.2 ([`bcfd872`](https://github.com/vpndetection-io/sdk-ruby-rails/commit/bcfd8727238891a32ab28d967e342cac60eb09e1))
