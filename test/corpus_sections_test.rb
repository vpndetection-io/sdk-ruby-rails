# frozen_string_literal: true

require_relative 'test_helper'
require 'rack/mock_request'

# The corpus's failed lookups, missing key, long agent and zoned address, each through a real request from a
# public peer to a local origin.
class CorpusSectionsTest < Minitest::Test
  include TestHelper

  MIDDLEWARE = TestHelper::CORPUS['middleware']
  PEER = '146.70.116.130'
  APP = lambda do |env|
    lookup = VPNDetection::Rails.lookup(env)
    body = JSON.generate('attached' => !lookup.nil?, 'answered' => !lookup&.result.nil?,
                         'error_kind' => lookup&.error&.kind&.to_s)
    [200, { 'content-type' => 'application/json' }, [body]]
  end

  # The `logger:` an error goes to.
  Errors = Struct.new(:lines) do
    def error(message) = lines << message
  end

  def setup
    @errors = []
    @warnings = []
  end

  def teardown
    @origin&.stop
  end

  def stack(**options)
    VPNDetection::Rails::Middleware.new(APP, logger: Errors.new(@errors), on_warn: ->(m) { @warnings << m },
                                             **options)
  end

  def visit(stack, env = {})
    response = Rack::MockRequest.new(stack).get('/', { 'REMOTE_ADDR' => PEER }.merge(env))
    [response.status, JSON.parse(response.body)]
  end

  def test_corpus_a_failed_lookup_is_said_once_and_the_request_let_through_or_refused
    failed = MIDDLEWARE.fetch('failedLookups')
    failed['cases'].product([false, true]).each do |c, closed|
      @errors.clear
      @warnings.clear
      @origin&.stop
      @origin = TestServer.new(delay: 0) { |_path| [c['status'], JSON.generate(c['body']), c['headers']] }
      subject = stack(client: VPNDetection::Client.new(base_url: @origin.base_url, cache: false, retries: 0),
                      block_condition: failed['condition'], fail_closed: closed)
      why = "#{c['name']}, fail_closed #{closed}"

      3.times do
        status, body = visit(subject)
        assert_equal closed ? 403 : 200, status, why
        next if closed

        assert body['attached'], why
        assert_equal failed['expect']['failOpen']['attached'], body['answered'], why
      end

      assert_equal 3, @origin.paths.length, why
      if c['log'].nil?
        assert_empty @errors + @warnings, why
        next
      end
      said, unsaid = c['log']['level'] == 'error' ? [@errors, @warnings] : [@warnings, @errors]
      assert_equal 1, said.length, "#{why}: #{said.inspect}"
      assert_empty unsaid, why
      assert_includes said.first, c['log']['names'], why
      refute_includes said.first, c['body'].values.first.to_s, why
    end
  end

  def test_corpus_a_middleware_given_no_key_says_so_once_when_built
    expect = MIDDLEWARE.fetch('noKey')
    expect['keys'].each do |key|
      @warnings.clear
      stack(api_key: key)
      assert_equal expect['warnings'], @warnings.length, key.inspect
      assert_includes @warnings.first, expect['names'], key.inspect
    end
    @warnings.clear
    stack(api_key: 'k_given')
    stack(client: VPNDetection::Client.new)
    assert_empty @warnings
  end

  def test_corpus_a_long_agent_is_cut_and_the_visitor_still_refused
    long = MIDDLEWARE.fetch('longAgent')
    long['agents'].each do |spec|
      agent = spec['prefix'] + (spec['repeat'] * spec['times'])
      @origin&.stop
      @origin = TestServer.new(delay: 0) do |path|
        path.bytesize > 8192 ? [414, '{"error":"URI too long"}'] : [200, JSON.generate('ip' => PEER, 'is_vpn' => true)]
      end
      subject = stack(api_key: 'k_long', base_url: @origin.base_url, allow_bots: true,
                      block_condition: long['condition'])

      response = Rack::MockRequest.new(subject).get('/', 'REMOTE_ADDR' => PEER, 'HTTP_USER_AGENT' => agent.b)

      assert_equal 403, response.status, spec['repeat']
      assert_equal long['expect']['requests'], @origin.paths.length
      sent = URI.decode_www_form(URI.parse(@origin.paths.first).query, Encoding::BINARY).to_h.fetch('user_agent')
      assert_equal agent.b.byteslice(0, spec['sentBytes']), sent.b
    end
  end

  def test_corpus_the_warning_for_a_zoned_address_holds_none_of_the_zone
    zoned = MIDDLEWARE['bogonWarning']['zoned']
    subject = stack(api_key: 'k_zone', ip_selector: ->(_r) { zoned['ip'] })

    status, body = visit(subject)

    assert_equal 200, status
    assert body['answered']
    assert_equal 1, @warnings.length
    assert_includes @warnings.first, "resolved the client address as #{zoned['names']},"
    refute_includes @warnings.first, 'forged log text'
  end

  # The base's Range and Symbol terms, and its path for a member the plan lacks, reach a request.
  def test_a_range_and_a_symbol_refuse_and_a_missing_member_is_warned_of
    body = { 'ip' => PEER, 'is_vpn' => true, 'vpn' => { 'provider' => 'mullvad' } }
    @origin = TestServer.new(delay: 0) { |_path| [200, JSON.generate(body)] }
    client = VPNDetection::Client.new(base_url: @origin.base_url, cache: false)

    response = Rack::MockRequest.new(stack(client: client, block_condition: { vpn: { provider: :Mullvad } }))
                                .get('/', 'REMOTE_ADDR' => PEER)
    assert_equal 403, response.status
    assert_equal 200, visit(stack(client: client, block_condition: { vpn: { confidence: 'high' } })).first
    assert_equal 1, @warnings.length
    assert_includes @warnings.first, 'vpn.confidence'
    assert_raises(ArgumentError) { stack(client: client, block_condition: { vpn: { provider: /mull/ } }) }
  end
end
