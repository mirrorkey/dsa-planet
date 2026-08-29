# frozen_string_literal: true

require 'minitest/autorun'
require 'yaml'

# Keeps untrusted issue-form values out of shell scripts and limits workflow authority.
class FeedRequestWorkflowTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)
  WORKFLOW = YAML.safe_load_file(File.join(ROOT, '.github/workflows/feed-request.yml'), aliases: true)
  TEST_WORKFLOW = YAML.safe_load_file(File.join(ROOT, '.github/workflows/feed-request-security.yml'), aliases: true)
  ISSUE_FORM = YAML.safe_load_file(File.join(ROOT, '.github/ISSUE_TEMPLATE/feed-request.yml'), aliases: true)
  JOB = WORKFLOW.fetch('jobs').fetch('include-feed')
  STEPS = JOB.fetch('steps')

  def test_passes_issue_json_through_the_environment
    step = STEPS.find { |candidate| candidate['name'] == 'Add feed to planet.ini' }

    assert_equal 'bundle exec ruby tests/feed_request.rb', step.fetch('run')
    assert_equal '${{ steps.parse-issue.outputs.json }}', step.fetch('env').fetch('FEED_REQUEST_JSON')
    refute_includes step.fetch('run'), '${{'
  end

  def test_run_scripts_do_not_include_issue_form_values
    scripts = STEPS.filter_map { |step| step['run'] }.join("\n")

    refute_includes scripts, 'steps.parse-issue.outputs.json'
    refute_includes scripts, 'fromJSON('
  end

  def test_requires_a_maintainer_applied_label
    assert_nil ISSUE_FORM['labels']
    assert_includes JOB.fetch('if'), "github.event.label.name == 'addition'"
    assert_includes JOB.fetch('if'), "github.event.issue.state == 'open'"
  end

  def test_uses_only_required_write_permissions
    assert_equal(
      { 'pull-requests' => 'write', 'contents' => 'write', 'issues' => 'write' },
      JOB.fetch('permissions')
    )
  end

  def test_pins_actions_to_commits
    test_steps = TEST_WORKFLOW.fetch('jobs').values.flat_map { |job| job.fetch('steps') }
    action_references = (STEPS + test_steps).filter_map { |step| step['uses'] }

    assert_equal 7, action_references.length
    action_references.each { |reference| assert_match(/@[0-9a-f]{40}\z/, reference) }
  end

  def test_uses_the_validated_slug_for_later_steps
    check_step = STEPS.find { |candidate| candidate['name'] == 'Check Feed' }
    pull_request_step = STEPS.find { |candidate| candidate['uses']&.start_with?('peter-evans/create-pull-request@') }

    assert_equal '${{ steps.add-feed-to-ini.outputs.chapter_slug }}', check_step.fetch('env').fetch('CHAPTER_NAME')
    expected_branch = 'add-${{ steps.add-feed-to-ini.outputs.chapter_slug }}'
    assert_equal expected_branch, pull_request_step.fetch('with').fetch('branch')
  end
end
