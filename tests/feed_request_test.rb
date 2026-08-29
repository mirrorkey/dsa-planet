# frozen_string_literal: true

require 'minitest/autorun'
require 'fileutils'
require 'tmpdir'

require_relative 'feed_request'

# Covers feed-request validation that does not require a network call.
class FeedRequestTest < Minitest::Test
  def test_optional_image_can_be_left_blank
    assert_nil download_and_convert_image({ 'image' => '', 'dsa-body' => 'Example DSA' })
    assert_nil download_and_convert_image({ 'dsa-body' => 'Example DSA' })
  end

  def test_chapter_slug_cannot_escape_the_avatar_directory
    assert_equal 'exampledsa', chapter_slug('../../Example DSA')
    assert_equal 'queensdsa', chapter_slug('Queens-DSA')
    assert_raises(OptionParser::InvalidOption) { chapter_slug('../../') }
  end

  def test_processes_request_without_an_avatar
    options = {
      'dsa-body' => 'Example DSA',
      'rss-feed' => 'https://example.org/feed.xml',
      'site' => 'https://example.org',
      'language' => 'EN',
      'image' => ''
    }
    public_uri = ->(value) { URI.parse(value) }

    result = process_json_argument(options, url_validator: public_uri)

    assert_equal 'Example DSA', result[:title]
    assert_equal 'https://example.org/feed.xml', result[:feed].to_s
    assert_equal 'https://example.org', result[:link].to_s
    assert_equal 'en', result[:location]
    assert_nil result[:avatar]
  end

  def test_rejects_an_existing_chapter_slug
    ini = IniFile.new
    ini['exampledsa'] = { 'title' => 'Existing DSA' }

    error = assert_raises(OptionParser::InvalidOption) do
      validate_chapter_available(ini, 'exampledsa')
    end

    assert_includes error.message, 'feed already uses chapter slug'
  end

  def test_rejects_an_existing_avatar_basename
    Dir.mktmpdir do |directory|
      Dir.chdir(directory) do
        FileUtils.mkdir_p(AV_DIR)
        File.write(File.join(AV_DIR, 'exampledsa.png'), 'existing image')

        error = assert_raises(OptionParser::InvalidOption) do
          validate_chapter_available(IniFile.new, 'exampledsa')
        end

        assert_includes error.message, 'avatar already uses chapter slug'
      end
    end
  end

  def test_converts_a_downloaded_raster_and_removes_the_source_file
    Dir.mktmpdir do |directory|
      Dir.chdir(directory) do
        FileUtils.mkdir_p(AV_DIR)
        response = png_response(directory)

        avatar = download_and_convert_image(
          { 'image' => 'https://example.org/avatar.png', 'dsa-body' => 'Example DSA' },
          url_validator: ->(value) { URI(value) }, http_get: ->(*) { response }
        )

        assert_equal 'exampledsa.webp', avatar
        assert File.file?(File.join(AV_DIR, avatar))
        refute File.exist?(File.join(AV_DIR, 'exampledsa.png'))
      end
    end
  end

  private

  def png_response(directory)
    source = File.join(directory, 'source.png')
    system('magick', '-size', '10x10', 'xc:white', '-fill', 'red', '-draw', 'rectangle 2,2 7,7', source,
           exception: true)
    PublicHttp::Response.new(
      status: 200,
      headers: { 'content-type' => 'image/png' },
      body: File.binread(source)
    )
  end
end
