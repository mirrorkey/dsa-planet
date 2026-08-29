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

  def test_chapter_name_is_not_interpolated_into_the_shell_script
    step = STEPS.find { |candidate| candidate['name'] == 'Set branch name' }

    assert_equal '${{ fromJSON(steps.parse-issue.outputs.json).dsa-body }}',
                 step.fetch('env').fetch('REQUESTED_CHAPTER_NAME')
    refute_includes step.fetch('run'), '${{'
  end
end
