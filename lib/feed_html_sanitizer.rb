# frozen_string_literal: true

require 'loofah'
require 'uri'

# Sanitizes HTML supplied by feeds before it is written into the generated
# site. The allowlist is limited to article markup; active content, embeds,
# forms, inline styling, and unknown attributes are removed.
# rubocop:disable Metrics/ModuleLength
module FeedHtmlSanitizer
  # HTML that can appear inside an article. Scripts, embeds, and form controls
  # are handled separately.
  ALLOWED_ELEMENTS = %w[
    a abbr address b blockquote br caption cite code col colgroup dd del details
    div dl dt em figcaption figure h2 h3 h4 h5 h6 hr i img li mark ol p pre q s
    small span strong sub summary sup table tbody td tfoot th thead time tr u ul
  ].freeze

  # Drop these tags and their contents. This keeps feed code and controls out of
  # the page, including labels for controls that would no longer work.
  BLOCKED_ELEMENTS = %w[
    base button embed form iframe input link math meta noscript object option
    script select style svg template textarea
  ].freeze

  # These attributes are safe on every allowed element.
  GLOBAL_ATTRIBUTES = %w[dir lang title].freeze

  # Extra attributes allowed for specific tags. Feed-supplied styles, classes,
  # IDs, event handlers, data attributes, and ARIA hooks are dropped.
  ELEMENT_ATTRIBUTES = {
    'a' => %w[href rel target],
    'blockquote' => %w[cite],
    'col' => %w[span],
    'img' => %w[alt height src title width],
    'q' => %w[cite],
    'td' => %w[colspan rowspan],
    'th' => %w[colspan rowspan scope],
    'time' => %w[datetime]
  }.freeze

  # Parse and validate these attributes before keeping them.
  URL_ATTRIBUTES = {
    'a' => %w[href],
    'blockquote' => %w[cite],
    'img' => %w[src],
    'q' => %w[cite]
  }.freeze

  HREF_SCHEMES = %w[http https mailto tel].freeze
  SOURCE_SCHEMES = %w[http https].freeze

  # Medium uses /_/stat for tracking images. The second pattern catches common
  # tracking endpoint names. Size checks below also catch 0x0 and 1x1 pixels.
  TRACKING_IMAGE_PATHS = [
    %r{/_(?:/|%2[fF])stat(?:[/?]|$)},
    %r{/(?:beacon|pixel|track(?:ing)?)(?:[./?]|$)}i
  ].freeze

  module_function

  def call(html, base_url:)
    fragment = Loofah.fragment(html.to_s)

    # Blocked tags lose their contents. Other unknown tags are unwrapped so
    # their text remains in the article.
    fragment.css(BLOCKED_ELEMENTS.join(',')).remove

    fragment.traverse do |node|
      next unless node.element?

      unless ALLOWED_ELEMENTS.include?(node.name)
        node.replace(node.children)
        next
      end

      sanitize_attributes(node, base_url)
      sanitize_link(node)
      sanitize_image(node)
    end

    fragment.to_html
  end

  def sanitize_attributes(node, base_url)
    node.attribute_nodes.each do |attribute|
      node.remove_attribute(attribute.name) unless allowed_attribute?(node, attribute)
    end

    sanitize_url_attributes(node, base_url)
  end

  def allowed_attribute?(node, attribute)
    allowed = GLOBAL_ATTRIBUTES + ELEMENT_ATTRIBUTES.fetch(node.name, [])
    allowed.include?(attribute.name.downcase)
  end

  def sanitize_url_attributes(node, base_url)
    URL_ATTRIBUTES.fetch(node.name, []).each do |attribute_name|
      next unless node.key?(attribute_name)

      normalized = normalize_url(node[attribute_name], base_url, attribute_name == 'href')
      normalized ? node[attribute_name] = normalized : node.remove_attribute(attribute_name)
    end
  end

  def normalize_url(value, base_url, href)
    value = value.to_s.strip
    # Keep fragment-only links for footnotes and section references.
    return value if href && value.start_with?('#')

    # Resolve relative URLs against the feed site before checking the scheme.
    uri = absolute_uri(value, base_url)
    return unless uri
    return unless allowed_url?(uri, href)

    uri.to_s
  rescue URI::Error
    nil
  end

  def absolute_uri(value, base_url)
    uri = URI.parse(value)
    return uri if uri.scheme
    return unless base_url

    URI.join(base_url, value)
  end

  def allowed_url?(uri, href)
    schemes = href ? HREF_SCHEMES : SOURCE_SCHEMES
    return false unless schemes.include?(uri.scheme&.downcase)

    !%w[http https].include?(uri.scheme.downcase) || !uri.host.nil?
  end

  def sanitize_link(node)
    return unless node.name == 'a'

    unless node['target'] == '_blank'
      node.remove_attribute('target')
      node.remove_attribute('rel')
      return
    end

    # Keep a new tab from accessing window.opener or receiving a referrer.
    rel = node['rel'].to_s.split | %w[noopener noreferrer]
    node['rel'] = rel.join(' ')
  end

  def sanitize_image(node)
    return unless node.name == 'img'

    if node['src'].nil? || tracking_image?(node)
      node.remove
      return
    end

    # Set these values here instead of accepting them from the feed.
    node['loading'] = 'lazy'
    node['decoding'] = 'async'
  end

  def tracking_image?(node)
    width = integer_attribute(node, 'width')
    height = integer_attribute(node, 'height')
    return true if width&.between?(0, 1) && height&.between?(0, 1)

    # Check the request path, not the host. Any feed may use these endpoints.
    path = URI.parse(node['src'].to_s).request_uri
    TRACKING_IMAGE_PATHS.any? { |pattern| path.match?(pattern) }
  rescue URI::Error
    true
  end

  def integer_attribute(node, name)
    Integer(node[name], exception: false)
  end
end
# rubocop:enable Metrics/ModuleLength
