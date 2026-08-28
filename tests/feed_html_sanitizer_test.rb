# frozen_string_literal: true

require 'minitest/autorun'

require_relative '../lib/feed_html_sanitizer'

# Exercises the sanitizer against representative feed markup and attack input.
class FeedHtmlSanitizerTest < Minitest::Test
  BASE_URL = 'https://example.org/news/'

  def sanitize(html)
    FeedHtmlSanitizer.call(html, base_url: BASE_URL)
  end

  def test_removes_active_content_event_handlers_and_unsafe_urls
    html = <<~HTML
      <p onclick="alert(1)">Hello<script>alert('xss')</script></p>
      <script async src="//platform.twitter.com/widgets.js"></script>
      <iframe src="https://attacker.example/embed"></iframe>
      <form action="https://attacker.example"><input name="email"></form>
      <svg><script>alert('svg xss')</script></svg>
      <a href="java&#x73;cript:alert(1)" style="color:red">bad link</a>
      <img src="data:image/svg+xml,evil" onerror="alert(1)">
    HTML

    output = sanitize(html)

    assert_includes output, '<p>Hello</p>'
    assert_includes output, '<a>bad link</a>'
    refute_includes output, '<img'
    refute_match(/script|iframe|form|input|svg|onclick|onerror|style|javascript:|data:/i, output)
  end

  def test_preserves_article_markup_and_resolves_relative_urls
    html = <<~HTML
      <figure>
        <img src="/images/photo.jpg" alt="Picket line" width="640" height="480">
        <figcaption><strong>Workers</strong> on the picket line.</figcaption>
      </figure>
      <p><a href="../statement">Read the statement</a></p>
    HTML

    output = sanitize(html)

    assert_includes output, 'src="https://example.org/images/photo.jpg"'
    assert_includes output, 'href="https://example.org/statement"'
    assert_includes output, '<strong>Workers</strong>'
    assert_includes output, 'loading="lazy"'
    assert_includes output, 'decoding="async"'
  end

  def test_removes_tracking_pixels
    html = <<~HTML
      <img src="https://medium.com/_/stat?event=post.clientViewed">
      <img src="https://tracker.example/pixel.gif" width="1" height="1">
      <img src="https://example.org/photo.jpg" width="600" height="400" alt="March">
    HTML

    output = sanitize(html)

    refute_includes output, 'medium.com'
    refute_includes output, 'tracker.example'
    assert_includes output, 'https://example.org/photo.jpg'
  end

  def test_unwraps_unknown_elements_without_discarding_article_text
    output = sanitize('<custom-card><p>Keep <strong>this</strong>.</p></custom-card>')

    assert_equal '<p>Keep <strong>this</strong>.</p>', output
  end

  def test_hardens_links_that_open_a_new_window
    output = sanitize('<a href="https://other.example/post" target="_blank" rel="author">Post</a>')

    assert_includes output, 'target="_blank"'
    assert_includes output, 'rel="author noopener noreferrer"'
  end

  def test_keeps_fragment_mail_and_phone_links_but_drops_other_schemes
    output = sanitize(<<~HTML)
      <a href="#section">Section</a>
      <a href="mailto:organizer@example.org">Email</a>
      <a href="tel:+15551234567">Call</a>
      <a href="file:///etc/passwd">File</a>
    HTML

    assert_includes output, 'href="#section"'
    assert_includes output, 'href="mailto:organizer@example.org"'
    assert_includes output, 'href="tel:+15551234567"'
    assert_includes output, '<a>File</a>'
  end
end
