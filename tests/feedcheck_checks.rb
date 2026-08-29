# frozen_string_literal: true

require 'rss'
require 'uri'

require_relative '../lib/public_http'

# Represents the three possible outcomes of an individual feed check.
module Status
  FAILED = :failed
  SKIPPED = :skipped
  PASSED = :passed

  module_function

  def combine(*statuses)
    return FAILED if statuses.include?(FAILED)
    return SKIPPED if statuses.include?(SKIPPED)

    PASSED
  end

  def failed?(status)
    status == FAILED
  end
end

def check_status_and_location(response, error_message)
  status = response.status.to_i
  location = response.headers['location']
  base_error = "#{error_message}(status code #{status}) "

  if status.between?(300, 399) && location
    return ["#{base_error}(google bot challenge) ", Status::SKIPPED] if google_challenge?(location)

    return ["#{base_error}(redirect to '#{location}') ", Status::FAILED]
  end

  return ["#{base_error}(access denied) ", Status::FAILED] if status == 403

  return [base_error, Status::FAILED] unless status == 200

  ['✓ ', Status::PASSED]
end

def google_challenge?(location)
  uri = URI.parse(location)
  uri.host&.end_with?('google.com') && uri.path == '/sorry/index'
rescue URI::InvalidURIError
  false
end

def request_data(url, error_message)
  PublicHttp.get(url, follow_redirects: false)
rescue PublicHttp::Error => e
  ["#{error_message}#{e.message} when trying to access '#{url}' ", Status::FAILED]
end

def parse_feed(feed)
  error_message = '✗ '
  response = request_data(feed, error_message)
  return response if response.is_a? Array

  begin
    parsed_feed = RSS::Parser.parse(response.body, false)

    return ["#{error_message}Unparseable feed format", Status::FAILED] unless parsed_feed
  rescue RSS::Error => e
    return ["#{error_message}Unusable Feed syntax: #{feed} (#{e.message})", Status::FAILED]
  end

  ['✓ ', Status::PASSED]
end

def check_single_url(url)
  error_message = '✗ '
  res = request_data(url, error_message)
  return res if res.is_a? Array

  check_status_and_location(res, error_message)
end

def check_urls(url_arr, checker: method(:check_single_url))
  results = url_arr.map { |url| checker.call(url) }

  [results.map(&:first).join, Status.combine(*results.map(&:last))]
end

def check_avatar(avatar, av_dir)
  return ['~ ', Status::SKIPPED] unless avatar

  return check_urls([avatar]) if avatar.include? '//'

  avatar_path = "#{av_dir}/#{avatar}"
  return ["✗ Avatar not found: #{avatar_path} ", Status::FAILED] unless File.file?(avatar_path)

  ['✓ ', Status::PASSED]
end

def accumulate_results(result, status, new_result)
  result << new_result.first

  Status.combine(status, new_result.last)
end

def check_link_and_feed(link, feed)
  link_result = check_single_url(link)
  feed_result = check_single_url(feed)
  message = link_result.first + feed_result.first
  status = Status.combine(link_result.last, feed_result.last)

  [[message, status], feed_result.last]
end

def check_source(key, section)
  result = [":: #{key} =>  "]
  avatar, link, feed = %w[avatar link feed].map { |k| section[k] if section.key?(k) }

  avatar_result = check_avatar(avatar, AV_DIR)
  status = accumulate_results(result, Status::PASSED, avatar_result)

  url_result, feed_status = check_link_and_feed(link, feed)
  status = accumulate_results(result, status, url_result)

  xml_result = feed_status == Status::PASSED ? parse_feed(feed) : ['~ ', Status::SKIPPED]
  status = accumulate_results(result, status, xml_result)

  [[result.compact.join, status], avatar]
end

def check_unused_files(av_dir, avatars)
  hackergotchis = Dir.foreach(av_dir).select { |f| File.file?("#{av_dir}/#{f}") }
  diff = (hackergotchis - avatars)

  return ["There are unused files in #{av_dir}: #{diff.sort.join(', ')}", Status::FAILED] unless diff.empty?

  [nil, Status::PASSED]
end
