# frozen_string_literal: true

require_relative 'test_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# `config.vpndetection` set in a file under config/initializers, through a Rails app booted in a process of its
# own. The same file places a middleware after ours, which has to be in the stack's list by then.
class InitializersTest < Minitest::Test
  KEY = 'k_initializer'
  PUBLIC_IP = '45.83.91.1'

  BOOT = <<~'RUBY'
    require 'json'
    require 'rails'
    require 'action_controller/railtie'
    require 'rack/mock_request'
    require 'vpndetection'
    require 'vpndetection/rails'
    require 'vpndetection/rails/railtie'

    class Marker
      def initialize(app) = @app = app

      def call(env)
        status, headers, body = @app.call(env)
        [status, headers.merge('x-marker' => 'ran'), body]
      end
    end

    class InitializerApp < ::Rails::Application
      config.root = ARGV[0]
      config.eager_load = false
      config.logger = Logger.new(nil)
      config.secret_key_base = 'x' * 64
      config.hosts.clear
      routes.append { root to: ->(_env) { [200, {}, ['handler ran']] } }
    end
    InitializerApp.initialize!

    response = Rack::MockRequest.new(InitializerApp).get('/', 'REMOTE_ADDR' => ARGV[1])
    puts JSON.generate('status' => response.status, 'marker' => response.headers['x-marker'])
  RUBY

  def boot(initializer)
    Dir.mktmpdir do |root|
      Dir.mkdir(File.join(root, 'config'))
      Dir.mkdir(File.join(root, 'config', 'initializers'))
      File.write(File.join(root, 'config', 'initializers', 'vpndetection.rb'), initializer)
      output, status = Open3.capture2e(RbConfig.ruby, '-I', File.expand_path('../lib', __dir__), '-e', BOOT,
                                       root, PUBLIC_IP)
      assert status.success?, output
      JSON.parse(output.lines.last)
    end
  end

  def origin
    TestServer.new(delay: 0) { |path| [200, JSON.generate({ 'ip' => path[1..], 'is_vpn' => true })] }
  end

  def test_the_options_an_initializer_sets_reach_the_middleware
    server = origin
    answer = boot(<<~RUBY)
      Rails.application.config.vpndetection = {
        api_key: '#{KEY}', base_url: '#{server.base_url}', block_condition: { is_vpn: true },
      }
    RUBY

    assert_equal 403, answer['status']
    assert_equal ["Bearer #{KEY}"], server.headers.map { |sent| sent['authorization'] }
  ensure
    server&.stop
  end

  def test_an_initializer_can_place_a_middleware_beside_ours
    server = origin
    answer = boot(<<~RUBY)
      Rails.application.config.vpndetection = { api_key: '#{KEY}', base_url: '#{server.base_url}' }
      Rails.application.config.middleware.insert_before VPNDetection::Rails::Middleware, Marker
    RUBY

    assert_equal({ 'status' => 200, 'marker' => 'ran' }, answer)
    assert_equal 1, server.paths.length
  ensure
    server&.stop
  end

  def test_enabled_false_in_an_initializer_looks_nobody_up
    server = origin
    answer = boot(<<~RUBY)
      Rails.application.config.vpndetection = {
        enabled: false, api_key: '#{KEY}', base_url: '#{server.base_url}', block_condition: { is_vpn: true },
      }
    RUBY

    assert_equal 200, answer['status']
    assert_empty server.paths
  ensure
    server&.stop
  end
end
