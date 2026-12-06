# frozen_string_literal: true

require 'fileutils'
require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# Exercises feed selection against an actual Git baseline without network requests.
class FeedCheckChangesTest < Minitest::Test
  CATALOG = <<~INI
    title = Original catalog

    [unchanged]
    feed = https://unchanged.example/feed
    [edited]
    feed = https://edited.example/old-feed
    [removed]
    feed = https://removed.example/feed
    [avatar-changed]
    feed = https://avatar.example/feed
    avatar = chapter.webp
  INI

  def setup
    @directory = Dir.mktmpdir
    %w[bin hackergotchi].each { |path| FileUtils.mkdir_p(File.join(@directory, path)) }
    FileUtils.cp(File.expand_path('../bin/feed_check_changes.rb', __dir__), File.join(@directory, 'bin'))
    write('bin/feed_check.rb', 'puts ARGV')
    write('planet.ini', CATALOG)
    write('hackergotchi/chapter.webp', 'avatar')
    git('init', '--quiet', '--template=')
    git('add', '--', 'planet.ini', 'hackergotchi/')
    git('-c', 'user.name=Feed Tests', '-c', 'user.email=feed-tests@example.org',
        '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'Add feed fixtures')
  end

  def teardown
    FileUtils.remove_entry(@directory)
  end

  def test_checks_added_edited_and_affected_feeds
    write('planet.ini', <<~INI)
      title = Renamed catalog

      [edited]
      feed = https://edited.example/new-feed
      [unchanged]
      feed = https://unchanged.example/feed
      [avatar-changed]
      feed = https://avatar.example/feed
      avatar = chapter.webp
      [added]
      feed = https://added.example/feed
    INI
    File.delete(File.join(@directory, 'hackergotchi/chapter.webp'))

    output, error, status = run_check('HEAD')
    assert_predicate status, :success?, error
    assert_equal %w[edited avatar-changed added], output.lines(chomp: true)
  end

  def test_skips_validation_when_sources_match_the_base
    output, error, status = run_check('HEAD')
    assert_predicate status, :success?, error
    assert_equal "::notice::No new or changed feeds to check.\n", output
  end

  def test_checks_every_source_when_there_is_no_previous_commit
    output, error, status = run_check('0' * 40)
    assert_predicate status, :success?, error
    assert_equal %w[unchanged edited removed avatar-changed], output.lines(chomp: true)
  end

  def test_preserves_a_validation_failure
    write('bin/feed_check.rb', 'exit 1')
    _, _, status = run_check('0' * 40)
    assert_equal 1, status.exitstatus
  end

  def test_fails_when_the_base_commit_cannot_be_read
    _, error, status = run_check('invalid-revision')
    refute_predicate status, :success?
    assert_includes error, 'Could not compare feed sources'
  end

  private

  def write(path, content)
    File.write(File.join(@directory, path), content)
  end

  def git(*arguments)
    _, error, status = Open3.capture3('git', *arguments, chdir: @directory)
    assert_predicate status, :success?, error
  end

  def run_check(revision)
    Open3.capture3(RbConfig.ruby, 'bin/feed_check_changes.rb', revision, chdir: @directory)
  end
end
