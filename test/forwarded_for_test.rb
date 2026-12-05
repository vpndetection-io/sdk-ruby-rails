# frozen_string_literal: true

require_relative 'test_helper'
require 'rackup/handler/webrick'

# A repeated `X-Forwarded-For` is one list (RFC 9110 section 5.3): a visitor's own line first and the proxy's
# line second must reach the selector as both, so the proxy-depth-1 selector picks the proxy's entry.
#
# Rack has no repeated header: a server rewrites the lines into the one `HTTP_X_FORWARDED_FOR` variable the
# middleware reads (RFC 3875 section 4.1.18), so nothing in this adapter can drop the second line. Rack::MockRequest
# takes that variable pre-joined and would prove nothing, so the request goes over a socket to a real server, WEBrick
# through rackup's handler, which joins the lines with ", ".
class ForwardedForTest < Minitest::Test
  include TestHelper

  FORGED = '8.8.4.4'
  PROXY = '45.83.91.1'

  APP = lambda do |env|
    lookup = VPNDetection::Rails.lookup(env)
    body = JSON.generate('ip' => lookup&.ip, 'xff' => env['HTTP_X_FORWARDED_FOR'],
                         'is_vpn' => lookup&.result&.is_vpn)
    [200, { 'content-type' => 'application/json' }, [body]]
  end

  def setup
    @calls = stub_lookups(
      PROXY => { body: { 'ip' => PROXY, 'is_vpn' => true } },
      FORGED => { body: { 'ip' => FORGED, 'is_vpn' => false } },
    )
  end

  def teardown
    Typhoeus::Expectation.clear
    return if @server.nil?

    @server.shutdown
    @thread.join
  end

  def serve(**options)
    stack = VPNDetection::Rails::Middleware.new(
      APP, client: VPNDetection::Client.new(cache: false, retries: 0), **options
    )
    @server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: 0, Logger: WEBrick::Log.new(File::NULL),
                                      AccessLog: [])
    @server.mount('/', Rackup::Handler::WEBrick, stack)
    @thread = Thread.new { @server.start }
    @server.listeners.first.addr[1]
  end

  # One request, one `X-Forwarded-For` line per value, as written to the socket.
  def get(port, *lines)
    socket = TCPSocket.new('127.0.0.1', port)
    socket.write("GET / HTTP/1.1\r\nHost: localhost\r\n#{lines.map { |line| "X-Forwarded-For: #{line}\r\n" }.join}" \
                 "Connection: close\r\n\r\n")
    response = socket.read
    socket.close
    assert_match(%r{\AHTTP/1\.1 200 }, response)
    JSON.parse(response.split("\r\n\r\n", 2).last)
  end

  def test_two_lines_reach_the_depth_one_selector_as_one_list_and_it_picks_the_proxys_entry
    port = serve(ip_selector: VPNDetection::Rails.xff_ip_selector(1))
    body = get(port, FORGED, PROXY)

    assert_equal "#{FORGED}, #{PROXY}", body['xff'], 'the server joins the lines with a comma and a space'
    assert_equal PROXY, body['ip'], "the proxy's entry, not the visitor's forged line"
    assert_equal true, body['is_vpn']
    assert_equal ["#{BASE_URL}/#{PROXY}"], @calls, 'only the proxy was looked up'
  end

  def test_the_same_chain_on_one_line_picks_the_same_entry
    port = serve(ip_selector: VPNDetection::Rails.xff_ip_selector(1))
    body = get(port, "#{FORGED}, #{PROXY}")

    assert_equal PROXY, body['ip']
    assert_equal ["#{BASE_URL}/#{PROXY}"], @calls
  end

  def test_the_left_most_entry_of_two_lines_is_the_first_lines_as_it_always_was
    port = serve(ip_selector: VPNDetection::Rails.xff_ip_selector(0))
    body = get(port, FORGED, PROXY)

    assert_equal FORGED, body['ip']
    assert_equal ["#{BASE_URL}/#{FORGED}"], @calls
  end
end
