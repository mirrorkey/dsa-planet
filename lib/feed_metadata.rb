# frozen_string_literal: true

require 'uri'
require 'yaml'
require 'date'

# Normalizes feed-derived metadata before Jekyll writes it as front matter.
module FeedMetadata
  LOCAL_AVATAR = /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/

  module_function

  def front_matter(data)
    # Jekyll pagination expects concrete date values. Copy shared objects so
    # Psych does not replace repeated timestamps with YAML aliases.
    YAML.dump(copy_for_yaml(data))
  end

  # Feed links may be relative or contain spaces. Normalize them before
  # accepting HTTP(S) URLs with a host and no embedded credentials.
  def http_url(value, base_url: nil)
    value = value.to_s.strip
    return if value.empty?

    uri = URI.parse(URI::RFC2396_PARSER.escape(value))
    unless uri.scheme
      return unless base_url

      uri = URI.join(base_url, value)
    end
    return unless uri.is_a?(URI::HTTP) && !uri.host.to_s.empty? && uri.userinfo.nil?

    uri.to_s
  rescue URI::Error, ArgumentError, TypeError
    nil
  end

  # A local avatar is a basename under hackergotchi. Reject path separators so
  # feed configuration cannot point outside that directory.
  def avatar(value)
    value = value.to_s.strip
    return if value.empty?
    return http_url(value) if URI.parse(value).scheme
    return unless value.match?(LOCAL_AVATAR) && !%w[. ..].include?(value)

    value
  rescue URI::Error
    nil
  end

  def copy_for_yaml(value)
    case value
    when Hash
      value.to_h { |key, child| [key.dup, copy_for_yaml(child)] }
    when Array
      value.map { |child| copy_for_yaml(child) }
    when String, Time, Date
      value.dup
    else
      value
    end
  end
  private_class_method :copy_for_yaml
end
