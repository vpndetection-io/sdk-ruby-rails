# frozen_string_literal: true

module VPNDetection
  module Rails
    # The client-address selectors, bound to a Rack request.
    #
    # There is no portable default, so this is yours to choose - but Rails
    # already has an answer for the common case, and it is the one to reach for
    # first.
    SELECTORS = VPNDetection::Middleware::Selectors.new do |request|
      VPNDetection::Middleware::RequestView.new(
        header: ->(name) { request.get_header("HTTP_#{name.upcase.tr('-', '_')}") },
        framework_ip: -> { framework_ip(request) }
      )
    end

    module_function

    # Rails' own answer where there is one, and Rack's otherwise.
    #
    # `ActionDispatch::RemoteIp` computes the visitor from `X-Forwarded-For`
    # minus your `config.action_dispatch.trusted_proxies` and leaves it on
    # `env['action_dispatch.remote_ip']`. That is the right fix behind a load
    # balancer, so it is read first - `Rack::Request#ip` does NOT consult it,
    # and using Rack's alone would silently ignore the trusted_proxies you
    # configured.
    #
    # **With nothing in front of the app server, Rails' answer can be forged**:
    # `RemoteIp` believes `X-Forwarded-For` from any peer outside
    # trusted_proxies, so a visitor names the address looked up. The middleware
    # says so once when it sees that setup.
    #
    # Outside Rails there is no such entry and this falls back to
    # `Rack::Request#ip`: the peer itself unless the peer is a trusted proxy
    # (loopback or private by default), and then the right-most
    # `X-Forwarded-For` entry that is no trusted proxy, under Rack 2 and 3
    # alike.
    def default_ip_selector
      SELECTORS.default
    end

    # @api private
    def framework_ip(request)
      # `to_s` because RemoteIp leaves a lazily-resolving object here, not a
      # String, and a lookup needs the address.
      rails = request.get_header('action_dispatch.remote_ip')
      return request.ip if rails.nil?
      return rails.to_s unless defined?(::ActionDispatch::RemoteIp::GetIp) &&
                               rails.instance_of?(::ActionDispatch::RemoteIp::GetIp)

      without_ports(request, rails)
    end

    # RemoteIp drops a peer written with a port. Before Rails 8.1 it drops
    # forwarded entries with ports too. Ask the same resolver with the app's
    # trusted proxies, leaving the request and its remote_ip alone.
    # @api private
    def without_ports(request, remote_ip)
      peer = request.get_header('REMOTE_ADDR').to_s.b
      bare_peer = VPNDetection::Middleware.without_port(peer)
      changes = {}
      changes['REMOTE_ADDR'] = bare_peer unless bare_peer == peer

      unless remote_ip_reads_forwarded?
        header = request.get_header('HTTP_X_FORWARDED_FOR').to_s.b
        if header.include?(':')
          entries = header.strip.split(/[,\s]+/)
          bare = entries.map { |entry| VPNDetection::Middleware.without_port(entry) }
          changes['HTTP_X_FORWARDED_FOR'] = bare.join(', ') unless bare == entries
        end
      end
      return remote_ip.to_s if changes.empty?

      # Preserve any disagreement Rails itself raises. On older Rails,
      # a Client-IP could win solely because Rails skipped the ported entry.
      forwarded = changes.key?('HTTP_X_FORWARDED_FOR')
      remote_ip.to_s if forwarded && request.get_header('HTTP_CLIENT_IP')
      ask_remote_ip(remote_ip, request.env.merge(changes), forwarded)
    end

    # @api private
    def ask_remote_ip(remote_ip, env, forwarded)
      check = remote_ip.instance_variable_get(:@check_ip)
      proxies = trusted_proxies(remote_ip)
      remote_ip.class.new(::ActionDispatch::Request.new(env), check, proxies).to_s
    rescue ::ActionDispatch::RemoteIp::IpSpoofAttackError
      raise unless forwarded

      env.delete('HTTP_CLIENT_IP')
      remote_ip.class.new(::ActionDispatch::Request.new(env), check, proxies).to_s
    end

    # @api private
    # The peer, when Rails' RemoteIp let a header that peer sent name the
    # visitor: `X-Forwarded-For`, `Client-IP` or, from Rails 8.1, `Forwarded`,
    # from a public address outside the proxies RemoteIp trusts, its defaults or
    # trusted_proxies.
    def forgeable_peer(request)
      remote_ip = request.get_header('action_dispatch.remote_ip')
      return nil if remote_ip.nil? || forwarding_header(request).nil?

      peer = VPNDetection::Middleware.without_port(request.get_header('REMOTE_ADDR').to_s.b)
      return nil unless public_address?(peer)

      proxies = trusted_proxies(remote_ip)
      return nil if proxies.nil? || trusted?(proxies, peer)

      peer
    end

    # How many entries left of the visitor's are read for a public address.
    PASSED_OVER_DEPTH = 10

    # @api private
    # The peer, when it is a proxy Rails trusts and `X-Forwarded-For` holds
    # another public address left of the one Rails took as the visitor, as it
    # does behind a CDN whose ranges are not in trusted_proxies.
    def passed_over_proxy(request, visitor = framework_ip(request))
      remote_ip = request.get_header('action_dispatch.remote_ip')
      return nil if remote_ip.nil?

      # `b` since a header holding a byte that is no UTF-8 would raise in `split`.
      header = request.get_header('HTTP_X_FORWARDED_FOR').to_s.b
      chain = header.split(',').map { |entry| VPNDetection::Middleware.without_port(entry.strip) }
      return nil if chain.length < 2

      peer = VPNDetection::Middleware.without_port(request.get_header('REMOTE_ADDR').to_s.b)
      proxies = trusted_proxies(remote_ip)
      return nil if proxies.nil? || !trusted?(proxies, peer)

      at = chain.rindex(visitor)
      return nil if at.nil?

      left = chain[[at - PASSED_OVER_DEPTH, 0].max...at]
      left.any? { |entry| entry != visitor && public_address?(entry) } ? peer : nil
    end

    # @api private
    # RemoteIp's own list, from the object it leaves in env; Rails has kept it
    # there as @proxies since 4.0.
    def trusted_proxies(remote_ip)
      proxies = remote_ip.instance_variable_get(:@proxies)
      proxies.respond_to?(:any?) ? proxies : nil
    end

    # @api private
    # A peer that is no address, `unix:` say, is no trusted proxy: `===` raises for it.
    def trusted?(proxies, address)
      proxies.any? { |proxy| proxy === address } # rubocop:disable Style/CaseEquality
    rescue IPAddr::Error
      false
    end

    # @api private
    # The first header on the request that can name the visitor to RemoteIp, or
    # nil. One it never reads would spend the only warning on a harmless request.
    def forwarding_header(request)
      names = { 'X-Forwarded-For' => 'HTTP_X_FORWARDED_FOR', 'Client-IP' => 'HTTP_CLIENT_IP' }
      names['Forwarded'] = 'HTTP_FORWARDED' if remote_ip_reads_forwarded? && forwarded_priority.include?(:forwarded)
      names.find { |_, key| !request.get_header(key).to_s.empty? }&.first
    end

    # @api private
    # The proxy, when a request through it carries `Forwarded` beside
    # `X-Forwarded-For` and Rack reads `Forwarded` first, as Rack 3 does by
    # default, and so does Rails' RemoteIp from 8.1, which asks Rack. A proxy
    # writing only `X-Forwarded-For`, as nginx does, passes the visitor's own
    # `Forwarded` through, and that names the address looked up.
    def passed_through_forwarded(request)
      return nil unless forwarded_priority.first == :forwarded
      return nil if request.get_header('action_dispatch.remote_ip') && !remote_ip_reads_forwarded?
      return nil if %w[HTTP_FORWARDED HTTP_X_FORWARDED_FOR].any? { |name| request.get_header(name).to_s.empty? }

      VPNDetection::Middleware.without_port(request.get_header('REMOTE_ADDR').to_s.b)
    end

    # @api private
    # Before 8.1 Rails' RemoteIp reads `X-Forwarded-For` alone, whatever Rack does.
    def remote_ip_reads_forwarded?
      defined?(::ActionPack) && ::ActionPack.gem_version >= Gem::Version.new('8.1')
    end

    # @api private
    # Rack 2 reads only `X-Forwarded-For`, and has no such setting (2.2.24).
    def forwarded_priority
      ::Rack::Request.respond_to?(:forwarded_priority) ? ::Rack::Request.forwarded_priority : [:x_forwarded]
    end

    # @api private
    def public_address?(ip)
      IPAddr.new(ip)
      !VPNDetection::Bogon.bogon?(ip)
    rescue IPAddr::Error
      false
    end

    # An address from `X-Forwarded-For`, ignoring Rails' trusted-proxy list.
    #
    # The LEFT-MOST entry (depth 0) is whatever the caller sent, because proxies
    # append to this header. Prefer `trusted_proxies`; reach for this only when
    # you cannot express your topology there.
    def xff_ip_selector(depth = 0)
      SELECTORS.xff(depth)
    end

    # An address from a single-value header your edge writes -
    # `header_ip_selector('CF-Connecting-IP')` behind Cloudflare. Falls back to
    # the Rails accessor when the header is absent.
    def header_ip_selector(name)
      SELECTORS.header(name)
    end
  end
end
