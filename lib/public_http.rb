# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'timeout'
require 'uri'

# Fetches public HTTP(S) resources without allowing access to runner-local networks.
module PublicHttp
  class Error < StandardError; end

  Response = Struct.new(:status, :headers, :body, keyword_init: true)
end

require_relative 'public_http/network_policy'

# Implements bounded HTTP requests on top of the public-network policy.
module PublicHttp
  DEFAULT_MAX_BYTES = 10 * 1024 * 1024
  MAX_REDIRECTS = 3
  OPEN_TIMEOUT = 10
  READ_TIMEOUT = 20
  USER_AGENT = 'dsa-planet-feed-check/1.0'

  module_function

  def get(value, **options)
    options = fetch_options(options)
    uri = public_uri(value, resolver: options.fetch(:resolver))
    response = options.fetch(:requester).call(
      uri, max_bytes: options.fetch(:max_bytes), resolver: options.fetch(:resolver)
    )
    return response unless options.fetch(:follow_redirects) && redirect?(response)

    follow_redirect(uri, response, options)
  rescue Error
    raise
  rescue OpenSSL::SSL::SSLError, SocketError, SystemCallError, Timeout::Error => e
    raise Error, "#{e.class}: #{e.message}"
  end

  def fetch_options(options)
    {
      max_bytes: DEFAULT_MAX_BYTES,
      redirects: MAX_REDIRECTS,
      follow_redirects: true,
      resolver: method(:resolve_addresses),
      requester: method(:request)
    }.merge(options)
  end

  def request(uri, max_bytes:, resolver:)
    last_error = nil
    public_addresses(uri.host, resolver: resolver).each do |address|
      return request_address(uri, address.to_s, max_bytes: max_bytes)
    rescue OpenSSL::SSL::SSLError, SocketError, SystemCallError, Timeout::Error => e
      last_error = e
    end

    raise last_error
  end

  def request_address(uri, address, max_bytes:)
    http = build_http(uri, address)
    request = Net::HTTP::Get.new(uri.request_uri, 'User-Agent' => USER_AGENT)

    http.start do
      http.request(request) { |net_response| return response_from(net_response, max_bytes: max_bytes) }
    end
  end

  def build_http(uri, address)
    http = Net::HTTP.new(uri.host, uri.port, nil)
    # Keep the hostname for TLS and the Host header, but connect to the address
    # that passed the public-network check above.
    http.ipaddr = address
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT
    http.write_timeout = READ_TIMEOUT
    http
  end

  def response_from(response, max_bytes:)
    Response.new(
      status: response.code.to_i,
      headers: response.each_header.to_h,
      body: read_body(response, max_bytes: max_bytes)
    )
  end

  def redirect?(response)
    response.status.between?(300, 399) && response.headers['location']
  end

  def follow_redirect(uri, response, options)
    redirects = options.fetch(:redirects)
    raise Error, 'too many redirects' if redirects.zero?

    redirect = URI.join(uri.to_s, response.headers.fetch('location'))
    get(redirect, **options.merge(redirects: redirects - 1))
  end

  def read_body(response, max_bytes:)
    content_length = response['content-length'].to_i
    raise Error, "response exceeds #{max_bytes} bytes" if content_length > max_bytes

    body = String.new(encoding: Encoding::BINARY)
    response.read_body do |chunk|
      raise Error, "response exceeds #{max_bytes} bytes" if body.bytesize + chunk.bytesize > max_bytes

      body << chunk
    end
    body
  end
end
