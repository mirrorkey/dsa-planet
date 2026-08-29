# frozen_string_literal: true

require 'rake/testtask'

task default: %w[build]

Rake::TestTask.new(:test) do |test|
  test.libs << 'tests'
  test.pattern = 'tests/**/*_test.rb'
end

desc 'update latest articles from feeds and build the jekyll planet'
task :build do
  # Load the wrapper inside Pluto so one malformed feed cannot stop later feeds.
  patch = File.expand_path('bin/pluto_fault_isolation.rb', __dir__)
  rubyopt = ["-r#{patch}", ENV['RUBYOPT']].compact.reject(&:empty?).join(' ')
  ok = system({ 'RUBYOPT' => rubyopt }, 'pluto update planet.ini')
  abort '::error::`pluto update` exited non-zero; refusing to build from incomplete feed data' unless ok
  ruby 'bin/jekyll_planet.rb'
end
