# frozen_string_literal: true

require 'minitest/autorun'

require_relative 'feed_request'

# Covers values that cross from feed-request processing back into the workflow.
class FeedRequestTest < Minitest::Test
  def test_chapter_slug_contains_only_lowercase_letters_and_numbers
    assert_equal 'exampledsa', chapter_slug('Example DSA')
    assert_equal 'queensdsa', chapter_slug('Queens-DSA')
    assert_equal 'exampledsa', chapter_slug('../../Example DSA')

    slug = chapter_slug("Example DSA'; echo nope")
    assert_equal 'exampledsaechonope', slug
    assert_match(/\A[a-z0-9]+\z/, slug)
  end

  def test_chapter_slug_requires_a_letter_or_number
    assert_raises(OptionParser::InvalidOption) { chapter_slug('../../') }
  end
end
