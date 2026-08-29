# frozen_string_literal: true

require 'minitest/autorun'

require_relative '../bin/pluto_fault_isolation'

# Verifies that one broken feed does not stop the remaining Pluto refreshes.
class PlutoFaultIsolationTest < Minitest::Test
  Feed = Struct.new(:key, :feed_url)

  def test_returns_the_worker_result_for_a_valid_feed
    refresher = refresher_with_worker_result(:updated)

    assert_equal :updated, refresher.send(:refresh_feed_worker, Feed.new('valid', 'https://example.org/feed'))
  end

  def test_logs_and_skips_a_feed_when_the_worker_raises
    refresher = refresher_with_worker_error(RuntimeError.new('malformed XML'))

    _stdout, stderr = capture_io do
      assert_nil refresher.send(:refresh_feed_worker, Feed.new('broken', 'https://example.org/broken'))
    end

    assert_includes stderr, "skipped feed 'broken' (https://example.org/broken)"
    assert_includes stderr, 'RuntimeError: malformed XML'
  end

  private

  def refresher_with_worker_result(result)
    refresher_with_worker { |_feed| result }
  end

  def refresher_with_worker_error(error)
    refresher_with_worker { |_feed| raise error }
  end

  def refresher_with_worker(&worker)
    Class.new do
      define_method(:refresh_feed_worker, &worker)
      private :refresh_feed_worker
      prepend Pluto::FeedRefreshIsolation
    end.new
  end
end
