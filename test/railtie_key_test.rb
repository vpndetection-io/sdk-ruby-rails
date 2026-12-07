# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'

# The README's first Rails line, `config.vpndetection = { api_key: ... }`, through a Rails app booted in a process of
# its own, since one process holds one Rails app and railtie_test.rb's hands the middleware a client, which leaves
# the key out of the path. Nothing else read the key's way from the config to the wire: with the Railtie dropping
# `:api_key` all 44 tests of 3.0.1 passed. A public peer, so the lookup leaves, and a real origin, which records the
# header it was sent.
class RailtieKeyTest < Minitest::Test
  KEY = 'k_railtie_readme'
  PUBLIC_IP = '45.83.91.1'

  BOOT = <<~'RUBY'
    require 'json'
    require 'rails'
    require 'action_controller/railtie'
    require 'rack/mock_request'
    require 'vpndetection'
    require 'vpndetection/rails'
    require 'vpndetection/rails/railtie'

    class KeyApp < ::Rails::Application
      config.eager_load = false
      config.logger = Logger.new(nil)
      config.secret_key_base = 'x' * 64
      config.hosts.clear
      # The README's line, with the one option that points it at the test's own origin.
      config.vpndetection = { api_key: ARGV[0], base_url: ARGV[1] }
      routes.append do
        root to: lambda { |env|
          lookup = VPNDetection::Rails.lookup(env)
          [200, {}, [JSON.generate('ip' => lookup&.ip, 'is_vpn' => lookup&.result&.is_vpn)]]
        }
      end
    end
    KeyApp.initialize!

    response = Rack::MockRequest.new(KeyApp).get('/', 'REMOTE_ADDR' => ARGV[2])
    puts JSON.generate('status' => response.status, 'body' => response.body)
  RUBY

  def test_the_key_the_readme_configures_reaches_the_origin_as_a_bearer_token
    origin = TestServer.new(delay: 0) { |path| [200, JSON.generate({ 'ip' => path[1..], 'is_vpn' => true })] }
    output, status = Open3.capture2e(RbConfig.ruby, '-I', File.expand_path('../lib', __dir__), '-e', BOOT,
                                     KEY, origin.base_url, PUBLIC_IP)

    assert status.success?, output
    answer = JSON.parse(output.lines.last)
    assert_equal 200, answer['status']
    assert_equal({ 'ip' => PUBLIC_IP, 'is_vpn' => true }, JSON.parse(answer['body']), 'the answer reached the app')
    assert_equal ["Bearer #{KEY}"], origin.headers.map { |sent| sent['authorization'] },
                 'the key was not sent as the Authorization header'
  ensure
    origin&.stop
  end
end
