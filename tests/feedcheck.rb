# frozen_string_literal: true

require 'inifile'

require_relative 'feedcheck_checks'
require_relative 'feedcheck_job_summary'

INI_FILE = 'planet.ini'
AV_DIR = 'hackergotchi'

def write_to_file(contents, filename)
  File.open(filename, 'w') { |file| file.write contents.join }
end

planet_srcs = IniFile.load(INI_FILE).to_h
did_any_fail = false
error_messages = []
avatars = ['default.webp']

queue = Queue.new
planet_srcs.each do |key, section|
  queue.push([key, section]) if ARGV.empty? || ARGV.include?(key)
end

workers = (0...4).map do
  Thread.new do
    loop do
      begin
        key, section = queue.pop(true)
      rescue ThreadError
        break
      end
      next unless section.is_a?(Hash) && (key != 'global')

      res, avatar = check_source(key, section)
      avatars << avatar
      puts res.first
      error_messages << res.first if Status.failed?(res.last)
      did_any_fail ||= Status.failed?(res.last)
    end
  end
end
workers.each(&:join)

unused_files_result = check_unused_files(AV_DIR, avatars) if ARGV.empty? || ARGV[0].nil? || !ARGV[0]
unless unused_files_result.nil? || !Status.failed?(unused_files_result.last)
  puts "::warning::#{unused_files_result.first}"
end

if did_any_fail
  puts 'Feed Errors Summary => (avatar) (link) (feed) (xml)'
  error_messages.each do |message|
    puts "::error#{message}"
  end
  unless unused_files_result.nil? || !Status.failed?(unused_files_result.last)
    error_messages << unused_files_result.first
  end
  create_job_summary(error_messages)
  abort
end
File.delete('error-summary.md') if File.exist?('error-summary.md')
puts '::notice::All feeds passed checks!'
