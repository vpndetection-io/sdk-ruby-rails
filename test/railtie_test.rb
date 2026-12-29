# frozen_string_literal: true

require_relative 'test_helper'
require 'rails'
require 'action_controller/railtie'
require 'rack/mock_request'
# Loaded here because test_helper required the gem before Rails was defined.
require 'vpndetection/rails/railtie'

# The Railtie, booted as an app configures it. Every other test builds the
# middleware by hand, so a key dropped on its way from `config.vpndetection`
# passed them all.
class RailtieTest < Minitest::Test
  include TestHelper

  GOOGLEBOT = 'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)'
  WARNINGS = []
  LOG = StringIO.new

  class App < ::Rails::Application
    config.eager_load = false
    config.logger = Logger.new(LOG)
    config.secret_key_base = 'x' * 64
    config.hosts.clear
    config.vpndetection = {
      client: VPNDetection::Client.new(cache: false, retries: 0),
      ip_selector: VPNDetection::Rails.header_ip_selector('X-Visitor'),
      block_condition: { is_vpn: true },
      allow_bots: true,
      on_warn: ->(message) { WARNINGS << message },
    }
    routes.append { root to: ->(_env) { [200, {}, ['handler ran']] } }
  end
  App.initialize!

  # One middleware serves every test, and logs a spent quota once a minute, so a test that reads the log
  # starts with the minute elapsed.
  def setup
    node = App.app
    node = node.instance_variable_get(:@app) until node.is_a?(VPNDetection::Rails::Middleware)
    node.instance_variable_get(:@core).instance_variable_set(:@logged_at, {})
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def test_the_configured_condition_reaches_the_middleware
    calls = stub_lookups(
      '45.83.91.1' => { body: { 'ip' => '45.83.91.1', 'is_vpn' => true } },
      '45.83.91.2' => { body: { 'ip' => '45.83.91.2', 'is_vpn' => false } },
    )
    blocked = Rack::MockRequest.new(App).get('/', 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => '45.83.91.1')
    allowed = Rack::MockRequest.new(App).get('/', 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => '45.83.91.2')

    assert_equal 403, blocked.status
    assert_equal 200, allowed.status
    assert_equal 'handler ran', allowed.body
    assert_equal 2, calls.length
  end

  # Some proxies write a visitor's address with its port. It was looked up as no address, which refused no one
  # and logged nothing.
  def test_an_address_written_with_its_port_is_refused
    calls = stub_lookups('45.83.91.1' => { body: { 'ip' => '45.83.91.1', 'is_vpn' => true } })
    env = { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => '45.83.91.1:51234' }
    response = Rack::MockRequest.new(App).get('/', env)

    assert_equal 403, response.status
    assert_equal ["#{BASE_URL}/45.83.91.1"], calls
  end

  # `allow_bots` from config.vpndetection: the request's own User-Agent reaches
  # the API, and a verified crawler passes the condition it meets.
  def test_allow_bots_reaches_the_middleware
    sent = []
    Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
      agent = (request.options[:params] || {}).transform_keys(&:to_s)['user_agent']
      ip = address_of(request)
      sent << [ip, agent]
      verdict = ip == '45.83.91.3' ? 'verified' : 'spoofed'
      json_response(200, { 'ip' => ip, 'is_vpn' => true,
                           'user_agent' => { 'agent' => 'Googlebot', 'kind' => 'bot', 'verdict' => verdict } })
    end
    headers = { 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_USER_AGENT' => GOOGLEBOT }
    verified = Rack::MockRequest.new(App).get('/', headers.merge('HTTP_X_VISITOR' => '45.83.91.3'))
    spoofed = Rack::MockRequest.new(App).get('/', headers.merge('HTTP_X_VISITOR' => '45.83.91.4'))

    assert_equal [['45.83.91.3', GOOGLEBOT], ['45.83.91.4', GOOGLEBOT]], sent
    assert_equal 200, verified.status
    assert_equal 'handler ran', verified.body
    assert_equal 403, spoofed.status
  end

  # A capped lookup is logged at error level to the app's own logger, which the Railtie's middleware
  # takes where config.vpndetection names none, and the request still reaches the handler.
  def test_a_capped_lookup_is_logged_to_the_rails_logger_and_the_request_passes
    capped = TestHelper::CORPUS['middleware']['capped']['body']
    stub_lookups(capped['ip'] => { body: capped })
    LOG.truncate(0)
    LOG.rewind
    response = Rack::MockRequest.new(App).get('/', 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => capped['ip'])

    assert_equal 200, response.status
    assert_equal 'handler ran', response.body
    assert_match(/\bERROR\b.*quota_exceeded/, LOG.string)
  end

  # nil is unset, as `config.vpndetection.logger = nil` writes it. Through 3.0.7 it kept Rails.logger out
  # and the line went to standard error.
  def test_a_logger_of_nil_is_the_rails_logger
    stub_lookups('45.83.91.1' => { status: 401, body: { 'error' => 'invalid API key' } })
    { 'as an option' => { logger: nil }, 'from the config' => { settings: -> { { logger: nil } } } }.each do |name, extra|
      stack = VPNDetection::Rails::Middleware.new(
        ->(_env) { [200, {}, []] }, client: VPNDetection::Client.new(cache: false, retries: 0),
                                    ip_selector: ->(_request) { '45.83.91.1' }, **extra
      )
      before = LOG.string.length
      Rack::MockRequest.new(stack).get('/')

      assert_includes LOG.string[before..], 'unauthorized', name
    end
  end

  # A key past its quota is a 429 with no answer, and is logged to the app's own logger as a capped answer is.
  def test_a_spent_quota_is_logged_to_the_rails_logger_and_the_request_passes
    spent = TestHelper::CORPUS['middleware']['quotaSpent']
    ip = '45.83.91.5'
    stub_lookups(ip => { status: spent['status'], body: spent['body'], headers: spent['headers'] })
    LOG.truncate(0)
    LOG.rewind
    response = Rack::MockRequest.new(App).get('/', 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => ip)

    assert_equal 200, response.status
    assert_equal 'handler ran', response.body
    assert_match(/\bERROR\b.*quota_exceeded/, LOG.string)
  end

  def test_it_sits_right_after_rails_own_remote_ip
    stack = App.middleware.map(&:klass)

    assert_equal stack.index(ActionDispatch::RemoteIp) + 1, stack.index(VPNDetection::Rails::Middleware)
  end
end
