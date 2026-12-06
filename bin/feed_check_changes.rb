# frozen_string_literal: true

require 'inifile'
require 'open3'
require 'rbconfig'

def git_output(*arguments)
  output, error, status = Open3.capture3('git', *arguments)
  abort "Could not compare feed sources: #{error.strip}" unless status.success?

  output
end

abort 'Usage: ruby bin/feed_check_changes.rb BASE_REVISION' unless ARGV.one?

base_revision = ARGV.first
previous_feeds = {}
changed_avatars = []

# GitHub sends an all-zero before SHA when the branch has no previous commit.
unless base_revision.match?(/\A0{40}\z/)
  previous_catalog = git_output('show', '--end-of-options', "#{base_revision}:planet.ini")
  previous_feeds = IniFile.new(content: previous_catalog).to_h
  changed_avatars = git_output(
    'diff', '--name-only', '--no-renames', '-z', '--end-of-options', base_revision, '--', 'hackergotchi/'
  ).split("\0")
end

feed_names = IniFile.load('planet.ini').to_h.filter_map do |name, settings|
  next if name == 'global'

  avatar_path = File.join('hackergotchi', settings['avatar'].to_s)
  name if previous_feeds[name] != settings || changed_avatars.include?(avatar_path)
end

if feed_names.empty?
  puts '::notice::No new or changed feeds to check.'
  exit
end

exec(RbConfig.ruby, File.join(__dir__, 'feed_check.rb'), *feed_names)
