# frozen_string_literal: true

require 'minitest/autorun'

require_relative 'feedcheck_checks'

# Covers the distinct pass, skip, and failure states used by feed checks.
class FeedcheckChecksTest < Minitest::Test
  def test_statuses_remain_distinct_when_combined
    assert_equal Status::PASSED, Status.combine(Status::PASSED, Status::PASSED)
    assert_equal Status::SKIPPED, Status.combine(Status::PASSED, Status::SKIPPED)
    assert_equal Status::FAILED, Status.combine(Status::SKIPPED, Status::FAILED)
    assert Status.failed?(Status::FAILED)
    refute Status.failed?(Status::SKIPPED)
  end

  def test_google_challenge_is_skipped_instead_of_passed
    response = PublicHttp::Response.new(
      status: 302,
      headers: { 'location' => 'https://www.google.com/sorry/index' },
      body: ''
    )

    message, status = check_status_and_location(response, 'error ')

    assert_includes message, 'google bot challenge'
    assert_equal Status::SKIPPED, status
  end

  def test_url_collection_keeps_a_skipped_result
    responses = {
      'https://example.org' => ['ok ', Status::PASSED],
      'https://example.org/feed' => ['skip ', Status::SKIPPED]
    }

    message, status = check_urls(responses.keys, checker: ->(url) { responses.fetch(url) })

    assert_equal 'ok skip ', message
    assert_equal Status::SKIPPED, status
  end
end
