# frozen_string_literal: true

require 'json'
require 'rack'

module VPNDetection
  module Rails
    # Rack middleware that classifies the visitor and optionally refuses the
    # request.
    #
    # Being Rack rather than Rails-specific is deliberate: the same object works
    # in Sinatra, Hanami, Roda or a bare Rack app, and the Railtie below is only
    # what saves a Rails user from inserting it by hand.
    #
    # Without a `block_condition` this only enriches the request and never
    # refuses one, leaving the decision to your own controllers. The answer is
    # on `request.env['vpndetection']`, or `VPNDetection::Rails.lookup(request)`.
    #
    # `allow_bots: true` sends the request's own `User-Agent` with its lookup and
    # never refuses a request whose crawler the answer calls `verified`.
    #
    # A lookup the client raises `:quota_exceeded` for, a spent quota, is a failed
    # lookup like any other: the request is let through with nothing attached but
    # the error, no condition is evaluated, and `fail_closed` refuses it. An answer
    # that ever carries `cap_reached` is the same, and is also logged at error
    # level, at most once a minute, to `logger:`, which is `Rails.logger` in a
    # Rails app. A refused key is logged there too, and a network failure, a
    # server error or a rate limit is warned of, each as seldom.
    #
    # An option no one reads, `block_conditon` for `block_condition`, builds all the
    # same and is warned of once, naming the nearest option; a stray key never raises.
    class Middleware
      ENV_KEY = 'vpndetection'

      # The options this adapter reads beside the core's: `on_blocked` here, and `enabled`, which
      # `config.vpndetection` takes to leave the middleware out. Known to the core, so none is a stray.
      OWN_OPTIONS = %i[on_blocked enabled].freeze

      # @param settings [#call, nil] answers more options when this is built,
      #   which the Railtie reads `config.vpndetection` through. `enabled: false`
      #   there leaves every request alone.
      def initialize(app, settings: nil, **options)
        @app = app
        options = settings.call.merge(options) unless settings.nil?
        return if !settings.nil? && options[:enabled] == false

        @on_blocked = options.delete(:on_blocked)
        # Refused here: a non-callable one raised NoMethodError on every refusal (3.0.1).
        unless @on_blocked.nil? || @on_blocked.respond_to?(:call)
          raise ArgumentError, "vpndetection: on_blocked must respond to call, not #{@on_blocked.inspect}"
        end
        @on_blocked ||= method(:refuse)
        # Only the default selector reads Rails' remote_ip, or Rack's ip. nil is unset.
        @check_forgery = options[:ip_selector].nil?
        @check_passed_through = @check_forgery
        @check_passed_over = @check_forgery
        @on_warn = options[:on_warn]
        # nil is unset: merged over the default, it sent the log to standard error instead.
        options[:logger] = rails_logger if options[:logger].nil?
        @core = VPNDetection::Middleware::Core.new(
          Rails.default_ip_selector, Rails::SELECTORS.user_agent, known_options: OWN_OPTIONS, **options
        )
      end

      def call(env)
        return @app.call(env) if @core.nil?

        request = ::Rack::Request.new(env)
        warn_forgeable(request) if @check_forgery
        warn_passed_through(request) if @check_passed_through
        lookup = @core.evaluate(request)
        return @app.call(env) if lookup.nil?

        # After the lookup, so a skipped request is never read for this: it resolves
        # remote_ip, which raises Rails' spoofing error on headers that disagree.
        warn_passed_over(request) if @check_passed_over
        env[ENV_KEY] = lookup
        return @on_blocked.call(request, lookup) if lookup.blocked?

        @app.call(env)
      end

      private

      # Where a capped lookup is logged unless `logger:` says otherwise: the app's own, in a Rails app.
      # A bare `Rails` constant with no logger, which a test bundle can define, is no Rails app.
      def rails_logger
        ::Rails.logger if defined?(::Rails) && ::Rails.respond_to?(:logger)
      end

      # Once: the setup is the same on every request.
      def warn_forgeable(request)
        peer = Rails.forgeable_peer(request)
        return if peer.nil?

        @check_forgery = false
        message = "a request carrying #{Rails.forwarding_header(request)} came from #{peer}, a public " \
                  'address outside config.action_dispatch.trusted_proxies, so Rails takes the visitor ' \
                  'from that header, which anyone connecting directly can set. If a proxy sits in front of this app, ' \
                  'add its addresses to trusted_proxies; if nothing does, pass ' \
                  'ip_selector: ->(request) { request.ip }.'
        say(message)
      end

      # Once, as above.
      def warn_passed_through(request)
        proxy = Rails.passed_through_forwarded(request)
        return if proxy.nil?

        @check_passed_through = false
        message = "a request through #{proxy} carries Forwarded beside X-Forwarded-For, and Rack " \
                  'reads Forwarded first. A proxy that writes only X-Forwarded-For, as nginx does, ' \
                  "passes a visitor's own Forwarded through, and that names the address looked up. " \
                  'If yours does, clear the header there (nginx: proxy_set_header Forwarded "";), ' \
                  'or set Rack::Request.forwarded_priority = [:x_forwarded] in config.ru.'
        say(message)
      end

      # Once, as above.
      def warn_passed_over(request)
        proxy = Rails.passed_over_proxy(request)
        return if proxy.nil?

        @check_passed_over = false
        message = "a request through #{proxy}, a trusted proxy, carries another public address in " \
                  'X-Forwarded-For left of the one taken as the visitor. If a CDN is in front of that ' \
                  "proxy, every visitor is looked up as the CDN's own edge: add its ranges to " \
                  'config.action_dispatch.trusted_proxies. A visitor can write that header too, so ' \
                  'ignore this where no CDN is.'
        say(message)
      end

      def say(message)
        @on_warn ? @on_warn.call(message) : Kernel.warn("[vpndetection] #{message}")
      end

      def refuse(_request, _lookup)
        body = JSON.generate({ 'error' => 'access denied' })
        [403, { 'content-type' => 'application/json' }, [body]]
      end
    end

    module_function

    # What the middleware found out about this visitor, or nil when it has not
    # run for this request or `skip` claimed it.
    def lookup(request)
      env = request.respond_to?(:env) ? request.env : request
      env[Middleware::ENV_KEY]
    end
  end
end
