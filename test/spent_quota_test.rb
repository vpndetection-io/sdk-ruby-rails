# frozen_string_literal: true

require_relative 'test_helper'
require 'rack/mock_request'

# A key past its quota gets a 429 `quota_exceeded` with no Retry-After and no answer. The base's core logs every
# `quota_exceeded` at error level, at most once a minute per middleware, whether the answer came capped or not;
# through a real request cycle the request still passes with nothing attached, or is refused under fail_closed.
class SpentQuotaTest < Minitest::Test
  include TestHelper

  SPENT = TestHelper::CORPUS['middleware']['quotaSpent']
  CAPPED = TestHelper::CORPUS['middleware']['capped']
  PUBLIC_IP = '45.83.91.1'

  APP = lambda do |env|
    lookup = VPNDetection::Rails.lookup(env)
    body = JSON.generate('attached' => !lookup.nil?, 'answered' => !lookup&.result.nil?,
                         'error_kind' => lookup&.error&.kind&.to_s, 'error_result' => !lookup&.error&.result.nil?)
    [200, { 'content-type' => 'application/json' }, [body]]
  end

  def setup
    @served = Hash.new { [SPENT['status'], JSON.generate(SPENT['body']), SPENT['headers']] }
    @served[CAPPED['body']['ip']] = [200, JSON.generate(CAPPED['body']), {}]
    @origin = TestServer.new(delay: 0) { |path| @served[path[1..]] }
    @base_url = @origin.base_url
    @log = StringIO.new
    @now = 1000.0
  end

  def teardown
    @origin&.stop
  end

  def build_stack(**options)
    stack = VPNDetection::Rails::Middleware.new(
      APP, client: VPNDetection::Client.new(base_url: @base_url, cache: false, retries: 0),
           ip_selector: ->(request) { request.get_header('HTTP_X_VISITOR') }, block_condition: SPENT['condition'],
           logger: Logger.new(@log), **options
    )
    stack.instance_variable_get(:@core).instance_variable_set(:@clock, -> { @now })
    stack
  end

  def visit(stack, visitor = PUBLIC_IP)
    response = Rack::MockRequest.new(stack).get('/', 'REMOTE_ADDR' => '127.0.0.1', 'HTTP_X_VISITOR' => visitor)
    [response.status, JSON.parse(response.body)]
  end

  def test_a_spent_quota_passes_with_nothing_attached_and_is_logged_once_a_minute
    stack = build_stack
    status, body = visit(stack)

    assert_equal SPENT['expect']['failOpen']['passes'] ? 200 : 403, status
    assert_equal SPENT['expect']['failOpen']['attached'], body['answered']
    assert_equal SPENT['expect']['log']['names'], body['error_kind']
    assert_equal false, body['error_result'], 'a spent quota carries no answer'
    assert_equal 1, @log.string.lines.length
    assert_match(/\bERROR\b/, @log.string)
    assert_includes @log.string, SPENT['expect']['log']['names']

    @now += SPENT['expect']['log']['atMostPerSeconds'] - 1
    3.times { assert_equal 200, visit(stack).first }
    assert_equal 1, @log.string.lines.length, 'a minute has not passed'
    assert_equal 4, @origin.paths.length, 'each request was refused by the origin'
    @now += 1
    visit(stack)
    assert_equal 2, @log.string.lines.length
  end

  def test_a_spent_quota_is_refused_under_fail_closed_and_logged
    status, = visit(build_stack(fail_closed: true))

    assert_equal SPENT['expect']['failClosed']['passes'] ? 200 : 403, status
    assert_equal 1, @log.string.lines.length
  end

  def test_a_capped_answer_and_a_spent_quota_share_one_minute
    stack = build_stack
    _, capped = visit(stack, CAPPED['body']['ip'])
    assert_equal true, capped['error_result'], 'the capped answer carries itself'
    _, spent = visit(stack)
    assert_equal false, spent['error_result']

    assert_equal 1, @log.string.lines.length
  end

  def test_a_failure_that_is_not_a_spent_quota_logs_nothing
    {
      'a 500' => [[500, JSON.generate('error' => 'lookup failed'), {}], 'server_error'],
      'a rate limit' => [[429, JSON.generate('error' => 'slow down'), { 'Retry-After' => '1' }], 'rate_limited'],
    }.each do |name, (response, kind)|
      @served['9.9.9.9'] = response
      status, body = visit(build_stack, '9.9.9.9')

      assert_equal 200, status, name
      assert body['attached'], "#{name}: no lookup was attached, so nothing was checked for a log"
      assert_equal kind, body['error_kind'], name
      assert_empty @log.string, "#{name} logs nothing"
    end
  end
end
