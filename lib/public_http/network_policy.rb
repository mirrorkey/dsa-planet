# frozen_string_literal: true

require 'ipaddr'
require 'resolv'
require 'uri'

# Rejects URLs that resolve to runner-local, private, reserved, or documentation networks.
module PublicHttp
  BLOCKED_NETWORKS = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8
    169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24
    192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24
    224.0.0.0/4 240.0.0.0/4 ::/128 ::1/128 ::ffff:0:0/96
    2001:db8::/32 fc00::/7 fe80::/10 ff00::/8
  ].map { |network| IPAddr.new(network) }.freeze

  module_function

  def public_uri(value, resolver: method(:resolve_addresses))
    uri = URI.parse(value.to_s.strip)
    unless %w[http https].include?(uri.scheme) && uri.host && !uri.host.empty? && uri.userinfo.nil?
      raise Error, "invalid public HTTP(S) URL: #{value}"
    end

    public_addresses(uri.host, resolver: resolver)
    uri
  rescue URI::InvalidURIError
    raise Error, "invalid public HTTP(S) URL: #{value}"
  end

  def public_addresses(host, resolver: method(:resolve_addresses))
    addresses = Array(resolver.call(host)).map { |address| IPAddr.new(address) }.uniq
    raise Error, "host did not resolve: #{host}" if addresses.empty?
    raise Error, "host resolves to a non-public address: #{host}" if addresses.any? { |address| blocked?(address) }

    addresses
  rescue IPAddr::InvalidAddressError, Resolv::ResolvError, SocketError => e
    raise Error, "could not resolve host #{host}: #{e.message}"
  end

  def resolve_addresses(host)
    Resolv.getaddresses(host)
  end

  def blocked?(address)
    BLOCKED_NETWORKS.any? { |network| network.include?(address) }
  end
end
