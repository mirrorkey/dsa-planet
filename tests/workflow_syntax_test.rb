# frozen_string_literal: true

require 'minitest/autorun'
require 'yaml'

# Ensures workflow edits remain valid YAML before GitHub attempts to load them.
class WorkflowSyntaxTest < Minitest::Test
  WORKFLOWS = Dir[File.expand_path('../.github/workflows/*.yml', __dir__)].freeze

  def test_all_workflows_parse_as_yaml
    WORKFLOWS.each do |workflow|
      YAML.safe_load_file(workflow, aliases: true)
    rescue Psych::SyntaxError => e
      flunk "#{File.basename(workflow)} is invalid YAML: #{e.message}"
    end
  end

  def test_remote_actions_are_pinned_to_commits
    WORKFLOWS.each do |workflow|
      File.foreach(workflow).with_index(1) do |line, line_number|
        next unless line.include?('uses:')

        reference = line[/uses:\s+\S+@([^\s#]+)/, 1]
        assert_match(/\A[0-9a-f]{40}\z/, reference,
                     "#{File.basename(workflow)}:#{line_number} does not pin its action to a commit")
      end
    end
  end
end
