# frozen_string_literal: true

require 'minitest/autorun'

require_relative '../lib/public_http'

# Covers public-network URL validation without making external requests.
class PublicHttpTest < Minitest::Test
  PUBLIC_RESOLVER = ->(_host) { ['93.184.216.34'] }

  def test_accepts_public_http_and_https_urls
    assert_equal 'https://example.org/feed.xml?format=rss',
                 PublicHttp.public_uri('https://example.org/feed.xml?format=rss', resolver: PUBLIC_RESOLVER).to_s
    assert_equal 'http://example.org/', PublicHttp.public_uri('http://example.org/', resolver: PUBLIC_RESOLVER).to_s
  end

  def test_rejects_non_http_urls_and_credentials
    assert_raises(PublicHttp::Error) { PublicHttp.public_uri('file:///etc/passwd', resolver: PUBLIC_RESOLVER) }
    assert_raises(PublicHttp::Error) do
      PublicHttp.public_uri('https://user:password@example.org/private', resolver: PUBLIC_RESOLVER)
    end
  end

  def test_rejects_private_loopback_link_local_and_mixed_dns_answers
    blocked_answers = [
      ['127.0.0.1'],
      ['10.0.0.5'],
      ['169.254.169.254'],
      ['::1'],
      ['fd00::1'],
      ['93.184.216.34', '192.168.1.5']
    ]

    blocked_answers.each do |answers|
      resolver = ->(_host) { answers }
      assert_raises(PublicHttp::Error) { PublicHttp.public_uri('https://example.org/', resolver: resolver) }
    end
  end

  def test_rejects_hosts_that_do_not_resolve
    resolver = ->(_host) { [] }

    assert_raises(PublicHttp::Error) { PublicHttp.public_uri('https://missing.example/', resolver: resolver) }
  end

  def test_revalidates_the_destination_of_a_redirect
    redirect = PublicHttp::Response.new(
      status: 302,
      headers: { 'location' => 'http://169.254.169.254/latest/meta-data/' },
      body: ''
    )
    resolver = lambda do |host|
      host == 'example.org' ? ['93.184.216.34'] : [host]
    end

    requester = ->(_uri, **) { redirect }

    assert_raises(PublicHttp::Error) do
      PublicHttp.get('https://example.org/avatar', resolver: resolver, requester: requester)
    end
  end

  def test_pins_the_http_connection_to_the_checked_address
    uri = URI.parse('https://example.org/feed.xml')
    http = PublicHttp.send(:build_http, uri, '93.184.216.34')

    assert_equal 'example.org', http.address
    assert_equal '93.184.216.34', http.ipaddr
    assert http.use_ssl?
  end

  def test_stops_after_the_redirect_limit
    redirect = PublicHttp::Response.new(
      status: 302,
      headers: { 'location' => '/again' },
      body: ''
    )
    requests = 0
    requester = lambda do |_uri, **|
      requests += 1
      redirect
    end

    error = assert_raises(PublicHttp::Error) do
      PublicHttp.get('https://example.org/start', resolver: PUBLIC_RESOLVER,
                                                  requester: requester, redirects: 1)
    end

    assert_equal 'too many redirects', error.message
    assert_equal 2, requests
  end

  def test_rejects_a_streamed_response_over_the_size_limit
    response = Class.new do
      def [](_header)
        nil
      end

      def read_body
        yield '1234'
        yield '5678'
      end
    end.new

    error = assert_raises(PublicHttp::Error) do
      PublicHttp.send(:read_body, response, max_bytes: 7)
    end

    assert_includes error.message, 'response exceeds 7 bytes'
  end
end
