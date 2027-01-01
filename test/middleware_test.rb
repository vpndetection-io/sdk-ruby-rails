# frozen_string_literal: true

require_relative 'test_helper'
require 'rack/builder'
require 'rack/mock_request'

# The Rack middleware, driven through a real Rack stack, plus the shared corpus.
#
# A Rack::MockRequest connects from 127.0.0.1 by default, which is a bogon and
# is answered locally without a request. Anything that needs a served answer
# therefore has to arrive wearing a public address, through a selector.
class MiddlewareTest < Minitest::Test
  include TestHelper

  PUBLIC_IP = '45.83.91.1'
  MIDDLEWARE = TestHelper::CORPUS['middleware']

  APP = ->(env) do
    lookup = VPNDetection::Rails.lookup(env)
    body = JSON.generate(
      'ip' => lookup&.ip,
      'is_vpn' => lookup&.result&.is_vpn,
      'bogon' => lookup&.result&.bogon?,
      'error' => lookup&.error&.class&.name,
      'error_kind' => lookup&.error&.kind&.to_s,
      'answered' => !lookup&.result.nil?,
      'attached' => !lookup.nil?
    )
    [200, { 'content-type' => 'application/json' }, [body]]
  end

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def serving(body, status: 200)
    ip = body['ip'] || PUBLIC_IP
    calls = stub_lookups(ip => { status: status, body: body })
    [VPNDetection::Client.new(cache: false, retries: 0), calls]
  end

  # Rack::MockRequest sets NO REMOTE_ADDR, so without this every request would
  # resolve to nothing and exercise the unresolvable path instead of the one
  # under test.
  def call(headers: {}, env: {}, remote_addr: '127.0.0.1', **options)
    stack = VPNDetection::Rails::Middleware.new(APP, **options)
    env_headers = headers.transform_keys { |k| "HTTP_#{k.upcase.tr('-', '_')}" }
    response = Rack::MockRequest.new(stack)
                                .get('/', env_headers.merge(env)
                                                     .merge('REMOTE_ADDR' => remote_addr))
    [response.status, JSON.parse(response.body.empty? ? '{}' : response.body)]
  end

  # The README's Rack form, an API key from the environment and nothing else,
  # set and unset: every other test hands the middleware a client of its own.
  def test_it_builds_as_the_readme_does_from_a_key_alone
    [['k_readme', 'Bearer k_readme'], [nil, nil]].each do |key, header|
      seen = []
      Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
        seen << request.options[:headers]['Authorization']
        json_response(200, { 'ip' => PUBLIC_IP, 'is_vpn' => true })
      end
      saved = ENV.fetch('VPNDETECTION_API_KEY', nil)
      ENV['VPNDETECTION_API_KEY'] = key
      app = Rack::Builder.new do
        use VPNDetection::Rails::Middleware, api_key: ENV['VPNDETECTION_API_KEY']
        run APP
      end
      ENV['VPNDETECTION_API_KEY'] = saved

      body = JSON.parse(Rack::MockRequest.new(app).get('/', 'REMOTE_ADDR' => PUBLIC_IP).body)

      assert_equal true, body['is_vpn'], key.inspect
      assert_equal [header], seen, key.inspect
      Typhoeus::Expectation.clear
    end
  end

  # `timeout:` reaches the base's client, which refuses one past 2147483 seconds,
  # the longest curl holds. Through vpndetection 5.23.0 it took up to 2147483.647
  # and then failed every lookup with a raw Ethon::Errors::SetOption.
  def test_a_timeout_past_the_longest_curl_holds_is_refused_where_the_middleware_is_built
    assert_raises(ArgumentError) { VPNDetection::Rails::Middleware.new(APP, timeout: 2_147_483.5) }
    assert_instance_of VPNDetection::Rails::Middleware,
                       VPNDetection::Rails::Middleware.new(APP, timeout: 2_147_483)
  end

  def test_enriches_the_request_and_leaves_the_decision_to_the_app
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP })

    assert_equal 200, status
    assert body['attached']
    assert body['is_vpn']
    assert_equal PUBLIC_IP, body['ip']
    assert_equal 1, calls.length
  end

  def test_blocks_when_the_condition_matches_and_the_app_never_runs
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP },
                        block_condition: { 'is_vpn' => true })

    assert_equal 403, status
    assert_equal({ 'error' => 'access denied' }, body)
    assert_nil body['attached'], 'the app answered a blocked request'
  end

  def test_on_blocked_replaces_the_refusal
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true,
                        'vpn' => { 'provider' => 'nordvpn' } })
    refusal = lambda do |_request, lookup|
      [451, { 'content-type' => 'application/json' },
       [JSON.generate('why' => lookup.result.vpn['provider'])]]
    end
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP },
                        block_condition: { 'is_vpn' => true }, on_blocked: refusal)

    assert_equal 451, status
    assert_equal({ 'why' => 'nordvpn' }, body)
  end

  # `on_blocked: 5` raised NoMethodError on every refusal, `skip: 5` on every
  # request (vpndetection 6.1.0, which also built an `ip_selector: 5`): each is
  # refused where the middleware is built, and nil is unset.
  def test_a_callback_that_cannot_be_called_is_refused_where_the_middleware_is_built
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    [5, true, false, 'x', Object.new].each do |value|
      %i[on_blocked skip ip_selector].each do |option|
        assert_raises(ArgumentError, "#{option} #{value.inspect}") do
          VPNDetection::Rails::Middleware.new(APP, client: client, block_condition: { 'is_vpn' => true }, option => value)
        end
      end
    end
    assert_empty calls

    status, = call(client: client, ip_selector: nil, skip: nil, on_blocked: nil, remote_addr: PUBLIC_IP,
                   block_condition: { 'is_vpn' => true })
    assert_equal 403, status, 'nil is unset, as it was'
  end

  def test_skip_leaves_the_request_untouched
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP },
                        block_condition: { 'is_vpn' => true }, skip: ->(_r) { true })

    assert_equal 200, status
    refute body['attached']
    assert_empty calls
  end

  def test_a_failing_lookup_lets_the_visitor_through
    client, = serving({ 'ip' => PUBLIC_IP, 'error' => 'boom' }, status: 500)
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP },
                        block_condition: { 'is_vpn' => true })

    assert_equal 200, status
    assert_match(/VPNDetection/, body['error'])
  end

  def test_settings_refuse_an_explicitly_empty_condition_list
    assert VPNDetection::Rails::Middleware.new(APP, settings: -> { {} })
    assert_raises(ArgumentError) do
      VPNDetection::Rails::Middleware.new(APP, settings: -> { { block_condition: [] } })
    end
  end

  def test_active_support_json_leaves_the_api_key_and_visitor_out
    require 'active_support'
    require 'active_support/json'
    key = 'k_json'
    calls = stub_lookups(PUBLIC_IP => { body: { 'ip' => PUBLIC_IP, 'is_vpn' => true } })
    client = VPNDetection::Client.new(api_key: key)
    stack = VPNDetection::Rails::Middleware.new(APP, client: client)
    body = request_through(stack, remote_addr: PUBLIC_IP)
    assert body['answered']
    assert_equal 1, calls.length

    transport = client.instance_variable_get(:@transport)
    [client, client.oauth, client.database, transport, transport.config, stack].each do |holder|
      [JSON.generate(holder.as_json), JSON.generate(holder.as_json(only: :access_token))].each do |printed|
        refute_includes printed, key, holder.class.name
        refute_includes printed, PUBLIC_IP, holder.class.name
      end
    end
  end

  def test_remote_ip_looks_up_a_peer_written_with_its_port
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    body = request_through(remote_ip_stack(client: client), remote_addr: "#{PUBLIC_IP}:51234")

    assert_equal PUBLIC_IP, body['ip']
    assert body['is_vpn']
    assert_equal ["#{BASE_URL}/#{PUBLIC_IP}"], calls
  end

  def test_remote_ip_reads_forwarded_entries_with_ports_and_honors_the_apps_proxies
    ipv6 = '2001:4860:4860::8888'
    calls = stub_lookups(PUBLIC_IP => { body: { 'ip' => PUBLIC_IP } }, ipv6 => { body: { 'ip' => ipv6 } })
    proxies = [IPAddr.new('10.0.0.0/8'), IPAddr.new('45.83.91.9')]
    stack = remote_ip_stack(client: VPNDetection::Client.new(cache: false, retries: 0), proxies: proxies)
    { "#{PUBLIC_IP}:51234" => PUBLIC_IP, "[#{ipv6}]:443" => ipv6,
      "#{PUBLIC_IP}:51234, 45.83.91.9:443" => PUBLIC_IP }.each do |forwarded, visitor|
      body = request_through(stack, remote_addr: '10.0.0.5', headers: { 'X-Forwarded-For' => forwarded })

      assert_equal visitor, body['ip'], forwarded
      assert body['answered']
    end
    assert_equal 3, calls.length
  end

  def test_the_proxy_warning_recognizes_forwarded_entries_with_ports
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    messages = []
    stack = remote_ip_stack(client: client, on_warn: ->(m) { messages << m })
    headers = { 'X-Forwarded-For' => "45.83.91.9:443, #{PUBLIC_IP}:51234" }
    body = request_through(stack, remote_addr: '10.0.0.5:80', headers: headers)

    assert_equal PUBLIC_IP, body['ip']
    assert_equal ["#{BASE_URL}/#{PUBLIC_IP}"], calls
    assert_equal 1, messages.grep(/add its ranges to config.action_dispatch.trusted_proxies/).length
  end

  def test_a_client_header_never_replaces_a_forwarded_entry_with_a_port
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    stack = remote_ip_stack(client: client)
    headers = { 'X-Forwarded-For' => "#{PUBLIC_IP}:51234", 'Client-IP' => '45.83.91.9' }
    if ActionPack.gem_version >= Gem::Version.new('8.1')
      assert_raises(ActionDispatch::RemoteIp::IpSpoofAttackError) do
        request_through(stack, remote_addr: '10.0.0.5', headers: headers)
      end
    else
      body = request_through(stack, remote_addr: '10.0.0.5', headers: headers)
      assert_equal PUBLIC_IP, body['ip']
      assert_equal ["#{BASE_URL}/#{PUBLIC_IP}"], calls
    end
  end

  # Rails' RemoteIp leaves the trusted answer on the env, and Rack::Request#ip
  # does NOT read it - so using Rack's alone would silently ignore whatever
  # trusted_proxies the application configured. This is what makes the Railtie's
  # placement after RemoteIp mean anything.
  def test_rails_own_remote_ip_wins_over_racks
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    _, body = call(client: client,
                   env: { 'action_dispatch.remote_ip' => PUBLIC_IP },
                   headers: { 'X-Forwarded-For' => '203.0.113.9' })

    assert_equal PUBLIC_IP, body['ip']
    assert_equal 1, calls.length
  end

  # Rack's own `ip` reads X-Forwarded-For only when the connecting address is a
  # trusted proxy, as the loopback REMOTE_ADDR here is.
  def test_racks_default_reads_a_forwarded_header_from_a_trusted_proxy
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    _, body = call(client: client, headers: { 'X-Forwarded-For' => PUBLIC_IP })

    assert_equal PUBLIC_IP, body['ip']
    assert_equal 1, calls.length

    header_client, header_calls = serving({ 'ip' => '45.83.91.9', 'is_vpn' => true })
    _, body = call(client: header_client,
                   ip_selector: VPNDetection::Rails.header_ip_selector('CF-Connecting-IP'),
                   headers: { 'CF-Connecting-IP' => '45.83.91.9',
                              'X-Forwarded-For' => PUBLIC_IP })

    assert_equal '45.83.91.9', body['ip'], 'a named header must win over the chain'
    assert_equal 1, header_calls.length
  end

  # From a peer that is not a trusted proxy, Rack 3's `ip` is that peer, whatever
  # X-Forwarded-For says.
  def test_racks_default_ignores_a_forwarded_header_from_a_public_peer
    client, calls = serving({ 'ip' => '45.83.91.9', 'is_vpn' => true })
    _, body = call(client: client, remote_addr: '45.83.91.9', headers: { 'X-Forwarded-For' => PUBLIC_IP })

    assert_equal '45.83.91.9', body['ip']
    assert_equal 1, calls.length
  end

  # Rails' RemoteIp believes X-Forwarded-For, Client-IP and, from 8.1 and through
  # Rack 3, Forwarded from any peer outside trusted_proxies, so with nothing in
  # front of the app server a visitor names the address looked up. The default
  # still reads it; the middleware says so once.
  def test_warns_once_when_a_public_peer_names_the_visitor_to_rails
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    headers = { 'X-Forwarded-For' => PUBLIC_IP, 'Client-IP' => PUBLIC_IP }
    headers['Forwarded'] = "for=#{PUBLIC_IP}" if remote_ip_reads_forwarded?
    headers.each do |header, value|
      warnings = []
      stack = remote_ip_stack(client: client, on_warn: ->(m) { warnings << m })
      2.times do
        body = request_through(stack, remote_addr: '45.83.91.9', headers: { header => value })
        assert_equal PUBLIC_IP, body['ip'], 'the default must keep reading remote_ip'
      end

      assert_equal 1, warnings.length, header
      assert_includes warnings.first, "carrying #{header} came from 45.83.91.9"
      assert_includes warnings.first, 'trusted_proxies'
    end
    assert_equal headers.length * 2, calls.length
  end

  # Before 8.1 RemoteIp never reads Forwarded, so neither a visitor's own nor one
  # passed through a proxy names anybody, and neither spends the one warning a
  # forged X-Forwarded-For still has to get.
  def test_a_forwarded_header_rails_does_not_read_spends_no_warning
    skip 'RemoteIp reads Forwarded from Rails 8.1' if remote_ip_reads_forwarded?

    stub_lookups([PUBLIC_IP, '45.83.91.9'].to_h { |ip| [ip, { body: { 'ip' => ip, 'is_vpn' => true } }] })
    client = VPNDetection::Client.new(cache: false, retries: 0)
    warnings = []
    stack = remote_ip_stack(client: client, on_warn: ->(m) { warnings << m })
    forwarded = { 'Forwarded' => "for=#{PUBLIC_IP}" }
    body = request_through(stack, remote_addr: '45.83.91.9', headers: forwarded)
    assert_equal '45.83.91.9', body['ip']
    body = request_through(stack, remote_addr: '10.0.0.5', headers: forwarded.merge('X-Forwarded-For' => '45.83.91.9'))
    assert_equal '45.83.91.9', body['ip']
    assert_empty warnings

    body = request_through(stack, remote_addr: '45.83.91.9', headers: { 'X-Forwarded-For' => PUBLIC_IP })
    assert_equal PUBLIC_IP, body['ip']
    assert_equal 1, warnings.length
    assert_includes warnings.first, 'carrying X-Forwarded-For came from 45.83.91.9'
  end

  # nginx writes X-Forwarded-For and passes a visitor's Forwarded through, and
  # Rack 3 reads Forwarded first, for Rack::Request#ip and RemoteIp (from 8.1)
  # alike, so a forged one names the visitor even from a trusted proxy. The default
  # still reads it; the middleware says so once, in Rails and in a bare Rack app.
  # From actionpack 8.1.4.1 RemoteIp refuses the disagreement itself
  # (GHSA-2gff-2mmg-m73p), and the middleware leaves that refusal to Rails, as
  # the app's own remote_ip call would. Puma answers it with a 500, not a 400:
  # the address is first read above ShowExceptions, so nothing maps the error.
  def test_warns_once_when_a_trusted_proxy_passes_a_forwarded_header_through
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    nginx = { 'Forwarded' => "for=#{PUBLIC_IP}", 'X-Forwarded-For' => '45.83.91.9' }
    kinds = remote_ip_reads_forwarded? ? [true, false] : [false]
    kinds.each do |rails|
      warnings = []
      options = { client: client, on_warn: ->(m) { warnings << m } }
      stack = rails ? remote_ip_stack(**options) : VPNDetection::Rails::Middleware.new(APP, **options)
      2.times do
        if rails && remote_ip_refuses_a_disagreeing_forwarded?
          assert_raises(ActionDispatch::RemoteIp::IpSpoofAttackError) do
            request_through(stack, remote_addr: '10.0.0.5', headers: nginx)
          end
        else
          body = request_through(stack, remote_addr: '10.0.0.5', headers: nginx)
          assert_equal PUBLIC_IP, body['ip'], 'the default must keep reading what Rack reads'
        end
      end

      assert_equal 1, warnings.length, rails ? 'rails' : 'rack'
      assert_includes warnings.first, 'through 10.0.0.5'
      assert_includes warnings.first, 'proxy_set_header Forwarded "";'
      assert_includes warnings.first, 'Rack::Request.forwarded_priority = [:x_forwarded]'
    end
    looked_up = kinds.reject { |rails| rails && remote_ip_refuses_a_disagreeing_forwarded? }
    assert_equal looked_up.length * 2, calls.length
  end

  def remote_ip_reads_forwarded?
    require 'action_dispatch'
    ActionPack.gem_version >= Gem::Version.new('8.1')
  end

  def remote_ip_refuses_a_disagreeing_forwarded?
    require 'action_dispatch'
    ActionPack.gem_version >= Gem::Version.new('8.1.4.1')
  end

  # Each fix the warning names finds the visitor, and none warns: the header
  # cleared at the proxy, or Rack told to read X-Forwarded-For alone.
  def test_no_forwarded_warning_once_the_header_is_cleared_or_rack_reads_x_forwarded_for_alone
    client, calls = serving({ 'ip' => '45.83.91.9', 'is_vpn' => true })
    warnings = []
    options = { client: client, on_warn: ->(m) { warnings << m } }
    body = request_through(remote_ip_stack(**options), remote_addr: '10.0.0.5',
                                                       headers: { 'X-Forwarded-For' => '45.83.91.9' })
    assert_equal '45.83.91.9', body['ip']

    priority = Rack::Request.forwarded_priority
    begin
      Rack::Request.forwarded_priority = [:x_forwarded]
      [remote_ip_stack(**options), VPNDetection::Rails::Middleware.new(APP, **options)].each do |stack|
        [['10.0.0.5', { 'Forwarded' => "for=#{PUBLIC_IP}", 'X-Forwarded-For' => '45.83.91.9' }],
         ['45.83.91.9', { 'Forwarded' => "for=#{PUBLIC_IP}" }]].each do |peer, headers|
          body = request_through(stack, remote_addr: peer, headers: headers)
          assert_equal '45.83.91.9', body['ip'], headers.inspect
        end
      end
    ensure
      Rack::Request.forwarded_priority = priority
    end
    assert_empty warnings
    assert_equal 5, calls.length
  end

  def test_no_warning_behind_a_trusted_proxy_without_the_header_or_with_the_apps_selector
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    warnings = []
    on_warn = ->(m) { warnings << m }
    forwarded = { 'X-Forwarded-For' => PUBLIC_IP }
    [
      [remote_ip_stack(client: client, on_warn: on_warn), '10.0.0.5', forwarded, PUBLIC_IP],
      [remote_ip_stack(client: client, on_warn: on_warn), '127.0.0.1', forwarded, PUBLIC_IP],
      [remote_ip_stack(proxies: [IPAddr.new('45.83.91.0/24')], client: client, on_warn: on_warn),
       '45.83.91.9', forwarded, PUBLIC_IP],
      [remote_ip_stack(proxies: ['45.83.91.9'], client: client, on_warn: on_warn), '45.83.91.9', forwarded, PUBLIC_IP],
      [remote_ip_stack(client: client, on_warn: on_warn), PUBLIC_IP, {}, PUBLIC_IP],
      [remote_ip_stack(client: client, on_warn: on_warn, ip_selector: lambda(&:ip)), '45.83.91.9', forwarded,
       '45.83.91.9']
    ].each do |stack, peer, headers, visitor|
      body = request_through(stack, remote_addr: peer, headers: headers)

      assert body['attached'], "#{peer} #{headers}: no lookup was attached, so nothing was checked for a warning"
      assert_equal visitor, body['ip'], "#{peer} #{headers}"
    end

    assert_empty warnings
  end

  # nil is unset, as `config.vpndetection.ip_selector = nil` writes it: the default is read, so its
  # warnings are said. Through 3.0.6 a nil one kept the default and silenced all three.
  def test_an_ip_selector_of_nil_warns_as_the_default_does
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    warnings = []
    options = { client: client, ip_selector: nil, on_warn: ->(m) { warnings << m } }
    request_through(remote_ip_stack(**options), remote_addr: '45.83.91.9',
                                                headers: { 'X-Forwarded-For' => PUBLIC_IP })
    request_through(remote_ip_stack(**options), remote_addr: '10.0.0.5',
                                                headers: { 'X-Forwarded-For' => "#{PUBLIC_IP}, 45.83.91.9" })
    request_through(VPNDetection::Rails::Middleware.new(APP, **options),
                    remote_addr: '10.0.0.5',
                    headers: { 'Forwarded' => "for=#{PUBLIC_IP}", 'X-Forwarded-For' => '45.83.91.9' })

    assert_equal 3, warnings.length, warnings.inspect
    assert_includes warnings[0], 'came from 45.83.91.9'
    assert_includes warnings[1], 'a trusted proxy, carries another public address'
    assert_includes warnings[2], 'carries Forwarded beside X-Forwarded-For'
  end

  # Behind a CDN then nginx, with the CDN's ranges not trusted, Rails takes the CDN's edge as the visitor
  # and the visitor's own address stays to its left. Said once, however many requests.
  def test_warns_once_when_a_trusted_proxy_leaves_another_public_address_left_of_the_visitor
    edge = '45.83.91.9'
    client, calls = serving({ 'ip' => edge, 'is_vpn' => true })
    warnings = []
    stack = remote_ip_stack(client: client, on_warn: ->(m) { warnings << m })

    2.times do
      body = request_through(stack, remote_addr: '10.0.0.5', headers: { 'X-Forwarded-For' => "#{PUBLIC_IP}, #{edge}" })
      assert_equal edge, body['ip'], 'the default still reads remote_ip'
    end

    assert_equal 1, warnings.length, warnings.inspect
    assert_includes warnings.first, 'through 10.0.0.5, a trusted proxy'
    assert_includes warnings.first, 'add its ranges to config.action_dispatch.trusted_proxies'
    refute_includes warnings.first, PUBLIC_IP
    assert_equal 2, calls.length
  end

  # One public address, a private one left of it, a broken byte, and a CDN whose ranges are trusted.
  def test_no_passed_over_warning_where_nothing_public_is_left_of_the_visitor
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    warnings = []
    on_warn = ->(m) { warnings << m }
    [
      [nil, PUBLIC_IP],
      [nil, "10.0.0.7, #{PUBLIC_IP}"],
      [nil, "junk\xff, #{PUBLIC_IP}".b],
      [nil, "#{PUBLIC_IP}, #{PUBLIC_IP}"],
      [[IPAddr.new('45.83.92.0/24'), IPAddr.new('10.0.0.0/8')], "#{PUBLIC_IP}, 45.83.92.1"],
    ].each do |proxies, forwarded|
      stack = remote_ip_stack(proxies: proxies, client: client, on_warn: on_warn)
      body = request_through(stack, remote_addr: '10.0.0.5', headers: { 'X-Forwarded-For' => forwarded })

      assert_equal PUBLIC_IP, body['ip'], forwarded.inspect
    end

    assert_empty warnings
  end

  # A server can report a peer that is no address, and a skipped request is never read for the
  # warning, which would resolve remote_ip and raise on headers that disagree.
  def test_the_passed_over_check_never_fails_a_request
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    chain = { 'X-Forwarded-For' => "#{PUBLIC_IP}, 45.83.91.9" }
    ['', 'unix:', '10.0.0.5:123', 'fe80::1%br-lan'].each do |peer|
      body = request_through(remote_ip_stack(client: client, on_warn: ->(_m) {}), remote_addr: peer, headers: chain)

      assert body['attached'], peer.inspect
    end

    spoofed = chain.merge('Client-IP' => '45.83.91.77')
    stack = remote_ip_stack(client: client, skip: ->(_request) { true }, on_warn: ->(_m) {})
    body = request_through(stack, remote_addr: '10.0.0.5', headers: spoofed)

    refute body['attached'], 'skipped, and let through'
  end

  def remote_ip_stack(proxies: nil, **options)
    require 'action_dispatch'
    ActionDispatch::RemoteIp.new(VPNDetection::Rails::Middleware.new(APP, **options), true, proxies)
  end

  def request_through(stack, remote_addr:, headers: {})
    env = headers.transform_keys { |k| "HTTP_#{k.upcase.tr('-', '_')}" }
    JSON.parse(Rack::MockRequest.new(stack).get('/', env.merge('REMOTE_ADDR' => remote_addr)).body)
  end

  def test_a_header_selector_reads_the_edge_that_writes_it
    client, calls = serving({ 'ip' => '45.83.91.9', 'is_vpn' => true })
    _, body = call(client: client,
                   ip_selector: VPNDetection::Rails.header_ip_selector('CF-Connecting-IP'),
                   headers: { 'CF-Connecting-IP' => '45.83.91.9' })

    assert_equal '45.83.91.9', body['ip']
    assert_equal 1, calls.length
  end

  # A condition on a member the spec added on 2026-11-20, through the Rack form
  # with a key and a base URL: a real origin serves the corpus's paid carrier
  # answer to a request from that carrier's own public address.
  CARRIER = TestHelper::CORPUS['lookup'].find { |c| c['name'] == 'paid-carrier-ssh-smtp-bittorrent' }['body']

  def carrier_status(condition, answer = CARRIER)
    origin = TestServer.new(delay: 0) { |_path| [200, JSON.generate(answer)] }
    warnings = []
    app = Rack::Builder.new do
      use VPNDetection::Rails::Middleware, api_key: 'k_carrier', base_url: origin.base_url,
                                           block_condition: condition, on_warn: ->(m) { warnings << m }
      run APP
    end
    status = Rack::MockRequest.new(app).get('/', 'REMOTE_ADDR' => answer['ip']).status
    assert_equal ["/#{answer['ip']}"], origin.paths, condition.inspect
    assert_empty warnings, condition.inspect
    status
  ensure
    origin&.stop
  end

  def test_a_condition_on_a_new_flag_or_a_company_name_blocks
    assert_equal 403, carrier_status({ is_carrier: true })
    assert_equal 403, carrier_status({ company: { name: CARRIER['company']['name'] } })
    assert_equal 200, carrier_status({ company: { name: 'Someone Else' } })
  end

  # ISP Proxy IP, the same way: the corpus's widest answer is flagged, with a medium-confidence detail.
  ISPPROXY = TestHelper::CORPUS['lookup'].find { |c| c['name'] == 'max-full-shape' }['body']

  def test_a_condition_on_the_isp_proxy_flag_or_its_detail_blocks
    assert_equal 403, carrier_status({ is_ispproxy: true }, ISPPROXY)
    assert_equal 403, carrier_status({ ispproxy: { confidence: %w[high medium] } }, ISPPROXY)
    assert_equal 403, carrier_status({ ispproxy: { provider: ISPPROXY['ispproxy']['provider'] } }, ISPPROXY)
    assert_equal 200, carrier_status({ ispproxy: { confidence: 'low' } }, ISPPROXY)
  end

  # A keyless answer carries neither is_bot nor the AS's type. A condition on either never
  # matches, so the request goes through, and the report names the member, the AS's by its path.
  def test_a_condition_on_is_bot_or_the_as_type_without_a_key_is_reported_missing_never_matched
    keyless = { 'ip' => PUBLIC_IP, 'is_vpn' => true,
                'asn' => { 'asn' => 9009, 'name' => 'M247 Europe SRL', 'domain' => 'm247global.com',
                           'prefix' => '146.70.116.0/24', 'country' => 'US', 'rpki_status' => 'valid' } }
    { { is_bot: true } => 'is_bot', { asn: { type: 'hosting' } } => 'asn.type' }.each do |condition, member|
      client, = serving(keyless)
      warnings = []
      status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP },
                          block_condition: condition, on_warn: ->(m) { warnings << m })

      assert_equal 200, status, member
      assert_equal true, body['is_vpn'], "#{member}: the answer is read, and attached"
      assert_equal 1, warnings.length, member
      assert_match(/names #{Regexp.escape(member)}, which your plan does not include/, warnings.first)
      Typhoeus::Expectation.clear
    end
  end

  # An answer in the basics carries no is_vpn (spec 2026.11.28). A condition on it never matches,
  # so the request goes through with the answer attached, and the report names the member.
  def test_a_condition_on_is_vpn_past_a_free_keys_full_answers_is_reported_missing_never_matched
    basics = MIDDLEWARE['conditions'].find { |c| c['name'] == 'is-vpn-past-the-days-full-answers' }['body']
    client, = serving(basics)
    warnings = []
    status, body = call(client: client, ip_selector: ->(_r) { basics['ip'] },
                        block_condition: { is_vpn: true }, on_warn: ->(m) { warnings << m })

    assert_equal 200, status
    assert body['attached']
    assert_nil body['error'], 'the answer is read'
    assert_nil body['is_vpn'], 'absent, never false'
    assert_equal 1, warnings.length
    assert_match(/names is_vpn, which your plan does not include/, warnings.first)
  end

  # A capped answer is a failed lookup, through a real request cycle: the client raises quota_exceeded
  # for it, so no answer is attached and no condition is evaluated (this one WOULD match the capped body),
  # the request passes unless fail_closed refuses it, and the error is logged once a minute, at error level.
  def test_corpus_a_capped_lookup_is_a_failed_lookup_logged_at_error_once_a_minute
    c = MIDDLEWARE['capped']
    ip = c['body']['ip']
    would_match = { location: { country: c['body']['location']['country'] } }
    serving(c['body'])
    log = StringIO.new
    now = 1000.0
    options = { client: VPNDetection::Client.new(cache: false, retries: 0), ip_selector: ->(_r) { ip },
                block_condition: would_match, logger: Logger.new(log) }
    stack = VPNDetection::Rails::Middleware.new(APP, **options)
    stack.instance_variable_get(:@core).instance_variable_set(:@clock, -> { now })

    body = request_through(stack, remote_addr: '45.83.91.9')
    assert_equal 'VPNDetection::Error', body['error'], 'the request passed, with the failure on it'
    assert c['expect']['failOpen']['passes']
    assert_equal c['expect']['failOpen']['attached'], body['answered'], 'no answer is attached'
    assert_equal c['expect']['log']['names'], body['error_kind']
    assert_equal 1, log.string.lines.length
    assert_match(/\bERROR\b/, log.string)
    assert_includes log.string, c['expect']['log']['names']

    now += c['expect']['log']['atMostPerSeconds'] - 1
    3.times { assert_equal 200, Rack::MockRequest.new(stack).get('/', 'REMOTE_ADDR' => '45.83.91.9').status }
    assert_equal 1, log.string.lines.length, 'a minute has not passed'
    now += 1
    request_through(stack, remote_addr: '45.83.91.9')
    assert_equal 2, log.string.lines.length

    status, = call(**options, fail_closed: true, logger: Logger.new(StringIO.new))
    assert_equal c['expect']['failClosed']['passes'] ? 200 : 403, status
  end

  # The same lookup, uncapped, logs nothing and attaches its answer.
  def test_an_uncapped_request_logs_nothing
    log = StringIO.new
    client, = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true, 'cap_reached' => false })
    status, body = call(client: client, ip_selector: ->(_r) { PUBLIC_IP }, logger: Logger.new(log))

    assert_equal 200, status
    assert body['answered']
    assert_empty log.string
  end

  def test_a_private_client_address_is_answered_locally_and_never_blocks
    client, calls = serving({ 'ip' => PUBLIC_IP, 'is_vpn' => true })
    status, body = call(client: client, block_condition: { 'is_vpn' => true },
                        on_warn: ->(_m) {})

    assert_equal 200, status, 'local development must not lock you out of your own app'
    assert body['bogon']
    assert_empty calls
  end

  def test_a_condition_that_constrains_nothing_is_refused_at_construction
    error = assert_raises(ArgumentError) do
      VPNDetection::Rails::Middleware.new(APP, block_condition: { 'is_vpn' => false })
    end
    assert_match(/constrains nothing/, error.message)
  end

  def test_corpus_invalid_conditions_are_refused_at_construction
    MIDDLEWARE['invalidConditions'].each do |c|
      assert_raises(ArgumentError, "#{c['name']}: #{c['why']}") do
        VPNDetection::Rails::Middleware.new(APP, block_condition: c['condition'])
      end
    end
  end

  # One test per corpus case, so a failing case is named and cannot hide the ones after it. Each also reads
  # the lookup the middleware attached: with the middleware removed, 403 cases still failed their status, but
  # a case expecting a 200 passed whatever the app saw.
  MIDDLEWARE['conditions'].each do |c|
    define_method("test_corpus_condition_#{c['name'].tr('^A-Za-z0-9', '_')}") do
      why = "#{c['name']}: #{c['why']}"
      ip = c['bogon'] || c['body']['ip']
      client, calls = serving(c['body'] || { 'ip' => ip })
      warnings = []
      refused = []
      on_blocked = lambda do |_request, lookup|
        refused << lookup
        [403, { 'content-type' => 'application/json' }, ['{}']]
      end
      status, body = call(client: client, ip_selector: ->(_r) { ip }, block_condition: c['condition'],
                          on_warn: ->(m) { warnings << m }, on_blocked: on_blocked)
      blocked = c['expect']['blocked']

      assert_equal(blocked ? 403 : 200, status, why)
      assert_equal(blocked ? 1 : 0, refused.length, "#{why}: on_blocked ran once for a refusal and never otherwise")
      assert_attached(blocked ? refused.first : nil, body, ip, bogon: c.key?('bogon'), served: c['body'], why: why)
      assert_equal(c.key?('bogon') ? 0 : 1, calls.length, "#{why}: one lookup for a public address, none for a bogon")
      reported = warnings.grep(/does not include/)
      assert_equal(c['expect']['missing'].empty? ? 0 : 1, reported.length, why)
      c['expect']['missing'].each { |m| assert_match(/#{m}/, reported.first, why) }
    end
  end

  # What the middleware attached for the request: the lookup a refusal was handed, or what the app read from
  # `request.env['vpndetection']`. Its address is the one resolved and its answer is the one served.
  def assert_attached(lookup, body, ip, bogon:, served:, why:)
    is_vpn = bogon ? false : served['is_vpn']
    if lookup
      assert_equal ip, lookup.ip, "#{why}: the refused lookup's address"
      assert_equal true, lookup.blocked?, why
      assert_equal bogon, lookup.result.bogon?, "#{why}: bogon?"
      assert_same_or_nil is_vpn, lookup.result.is_vpn, "#{why}: the served answer's is_vpn"
    else
      assert body['attached'], "#{why}: the app saw no lookup on request.env"
      assert_equal ip, body['ip'], "#{why}: the attached lookup's address"
      assert body['answered'], "#{why}: the lookup carried no answer"
      assert_equal bogon, body['bogon'], "#{why}: bogon?"
      assert_same_or_nil is_vpn, body['is_vpn'], "#{why}: the served answer's is_vpn"
    end
  end

  # A member a plan does not serve reads as nil, which assert_equal no longer takes as the expected value.
  def assert_same_or_nil(want, got, message)
    want.nil? ? assert_nil(got, message) : assert_equal(want, got, message)
  end
end
