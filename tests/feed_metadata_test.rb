# frozen_string_literal: true

require 'minitest/autorun'

require_relative '../lib/feed_metadata'

# Covers front-matter serialization and metadata URL validation.
class FeedMetadataTest < Minitest::Test
  def test_front_matter_round_trips_untrusted_strings
    data = {
      'title' => "Quoted \"title\"\nadmin: true\n---\n<script>alert(1)</script>",
      'tags' => ['en']
    }

    serialized = FeedMetadata.front_matter(data)

    assert_equal data, YAML.safe_load(serialized, aliases: false)
    assert_equal 1, serialized.scan(/^---$/).length
  end

  def test_front_matter_does_not_emit_aliases_for_shared_values
    timestamp = Time.utc(2026, 8, 28, 12)

    serialized = FeedMetadata.front_matter('created_at' => timestamp, 'updated_at' => timestamp)
    loaded = YAML.safe_load(serialized, permitted_classes: [Time], aliases: false)

    assert_equal timestamp, loaded['created_at']
    assert_equal timestamp, loaded['updated_at']
    refute_match(/[&*]\d+/, serialized)
  end

  def test_accepts_absolute_and_relative_http_urls
    assert_equal 'https://example.org/post', FeedMetadata.http_url(' https://example.org/post ')
    assert_equal 'https://example.org/posts/one',
                 FeedMetadata.http_url('../posts/one', base_url: 'https://example.org/blog/feed.xml')
    assert_equal 'https://cdn.example.org/image.png',
                 FeedMetadata.http_url('//cdn.example.org/image.png', base_url: 'https://example.org/feed')
    assert_equal 'https://example.org/posts/one%20two', FeedMetadata.http_url('https://example.org/posts/one two')
  end

  def test_rejects_unsafe_or_malformed_urls
    unsafe_urls = [
      'javascript:alert(1)',
      'data:text/html,<script>alert(1)</script>',
      'file:///etc/passwd',
      'https://user:password@example.org/private',
      'https:///missing-host',
      '/relative-without-a-base'
    ]

    unsafe_urls.each { |url| assert_nil FeedMetadata.http_url(url) }
  end

  def test_accepts_safe_avatar_values
    assert_equal 'chapter.webp', FeedMetadata.avatar('chapter.webp')
    assert_equal 'https://example.org/chapter.png', FeedMetadata.avatar('https://example.org/chapter.png')
  end

  def test_rejects_unsafe_avatar_values
    unsafe_avatars = ['../secret.png', 'images/chapter.png', 'javascript:alert(1)', 'data:image/svg+xml,evil', '..']

    unsafe_avatars.each { |avatar| assert_nil FeedMetadata.avatar(avatar) }
  end

  def test_templates_escape_author_names_and_use_the_tracked_default_avatar
    atom = File.read(File.expand_path('../_layouts/atom.xml', __dir__))
    rss = File.read(File.expand_path('../_layouts/rss20.xml', __dir__))
    avatar = File.read(File.expand_path('../_includes/avatar.html', __dir__))

    assert_includes atom, '{{ post.author | xml_escape }}'
    assert_includes rss, '{{ post.author | xml_escape }}'
    assert_includes avatar, 'hackergotchi/default.webp'
    refute_includes avatar, 'hackergotchi/default.png'
  end
end
