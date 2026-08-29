# frozen_string_literal: true

require 'minitest/autorun'
require 'yaml'

# Verifies that issue-form values are data, not part of a generated shell script.
class FeedRequestWorkflowTest < Minitest::Test
  WORKFLOW = YAML.safe_load_file(File.expand_path('../.github/workflows/feed-request.yml', __dir__))
  STEPS = WORKFLOW.fetch('jobs').fetch('include-feed').fetch('steps')

  def test_feed_json_is_passed_through_the_environment
    step = STEPS.find { |candidate| candidate['name'] == 'Add feed to planet.ini' }

    assert_equal 'bundle exec ruby tests/feed_request.rb', step.fetch('run')
    assert_equal '${{ steps.parse-issue.outputs.json }}', step.fetch('env').fetch('FEED_REQUEST_JSON')
    refute_includes step.fetch('run'), '${{'
  end

  def test_uses_an_explicit_approval_label_and_minimum_write_permissions
    job = WORKFLOW.fetch('jobs').fetch('include-feed')
    permissions = job.fetch('permissions')

    assert_includes job.fetch('if'), "github.event.label.name == 'addition'"
    assert_includes job.fetch('if'), "github.event.issue.state == 'open'"
    assert_equal({ 'pull-requests' => 'write', 'contents' => 'write', 'issues' => 'write' }, permissions)
    refute permissions.key?('actions')
  end

  def test_uses_the_validated_chapter_slug_for_the_feed_check_and_branch
    check_step = STEPS.find { |candidate| candidate['name'] == 'Check Feed' }
    pr_step = STEPS.find { |candidate| candidate['uses']&.start_with?('peter-evans/create-pull-request@') }

    assert_includes check_step.fetch('run'), 'steps.add-feed-to-ini.outputs.chapter_slug'
    assert_equal 'add-${{ steps.add-feed-to-ini.outputs.chapter_slug }}', pr_step.fetch('with').fetch('branch')
  end

  def test_runs_the_unit_suite_before_processing_the_request
    test_index = STEPS.index { |candidate| candidate['name'] == 'Run unit tests' }
    request_index = STEPS.index { |candidate| candidate['name'] == 'Add feed to planet.ini' }

    assert_equal 'bundle exec rake test', STEPS.fetch(test_index).fetch('run')
    assert_operator test_index, :<, request_index
  end
end
