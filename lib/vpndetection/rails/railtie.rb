# frozen_string_literal: true

module VPNDetection
  module Rails
    # Inserts the middleware for a Rails app, configured from
    # `config.vpndetection`.
    #
    # Placed right after Rails' own RemoteIp, so `request.ip` already means
    # what your `trusted_proxies` say it means, and before the router, so a
    # refusal costs no controller work.
    #
    # Every key but `enabled` goes to the middleware as an option, so one it does
    # not read, a misspelling, is warned of when the app boots.
    #
    # The options are read when Rails builds the middleware stack, after the
    # files in config/initializers. The middleware takes its place before them,
    # so one of those can still put another middleware before or after it.
    class Railtie < ::Rails::Railtie
      config.vpndetection = ActiveSupport::OrderedOptions.new

      initializer 'vpndetection.middleware' do |app|
        next if app.config.vpndetection.to_h[:enabled] == false

        app.middleware.insert_after(
          ActionDispatch::RemoteIp, VPNDetection::Rails::Middleware,
          settings: -> { app.config.vpndetection.to_h }
        )
      end
    end
  end
end
