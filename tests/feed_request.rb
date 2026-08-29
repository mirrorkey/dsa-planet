# frozen_string_literal: true

require 'inifile'
require 'json'
require 'loofah'
require 'mini_magick'
require 'optparse'
require 'uri'

require_relative '../lib/public_http'

INI_FILE = 'planet.ini'
AV_DIR = 'hackergotchi'
MAX_IMAGE_BYTES = 5 * 1024 * 1024
MAX_IMAGE_PIXELS = 20_000_000
IMAGE_EXTENSIONS = {
  'image/gif' => '.gif',
  'image/jpeg' => '.jpg',
  'image/png' => '.png',
  'image/svg+xml' => '.svg',
  'image/webp' => '.webp'
}.freeze

def validate_url(url)
  PublicHttp.public_uri(url)
rescue PublicHttp::Error => e
  raise OptionParser::InvalidOption, e.message
end

def validate_language_code(code)
  raise OptionParser::InvalidOption, "invalid location: #{code}" unless code =~ /\A[A-Za-z]{2}\z/i

  code.downcase
end

def get_content(title, feed, link, avatar, location = nil)
  {
    'title' => title,
    'feed' => feed,
    'link' => link,
    'location' => location,
    'avatar' => avatar
  }.compact
end

def write_ini(ini, title)
  sorted_ini = IniFile.new(encoding: 'UTF-8')
  ini.each_section do |section|
    next if section == 'global'

    sorted_ini[section] = ini[section]
  end
  File.open(INI_FILE, 'w') do |file|
    file.puts "title = #{title}"
    file.puts ''
    file.write sorted_ini.to_s
  end
end

def sanitize_svg(filename)
  return unless File.extname(filename).downcase == '.svg'

  svg_data = File.read(filename)
  sanitized_svg = Loofah.scrub_fragment(svg_data, :prune).to_s
  File.open(filename, 'w') { |file| file.write(sanitized_svg) }
end

def convert_and_save_other_images(base_filename, filename)
  return filename if File.extname(filename).downcase == '.svg'

  image = MiniMagick::Image.new(filename)
  validate_image_dimensions(image)
  square_image(image)

  # save as webp
  image.format 'webp'
  filename = "#{base_filename}.webp"
  image.write(filename)

  filename
end

def validate_image_dimensions(image)
  return if image.width * image.height <= MAX_IMAGE_PIXELS

  raise OptionParser::InvalidOption, 'image dimensions are too large'
end

def square_image(image)
  image.fuzz '5%'
  image.trim
  max_side = [image.width, image.height].max
  image.combine_options do |options|
    options.gravity 'center'
    options.background 'transparent'
    options.extent "#{max_side}x#{max_side}"
  end
end

def prepare_image(uri, base_filename, http_get: PublicHttp.method(:get))
  response = http_get.call(uri, max_bytes: MAX_IMAGE_BYTES)
  raise OptionParser::InvalidOption, "image request returned HTTP #{response.status}" unless response.status == 200

  content_type = response.headers.fetch('content-type', '').split(';').first.to_s.downcase
  extension = IMAGE_EXTENSIONS[content_type]
  raise OptionParser::InvalidOption, "unsupported image content type: #{content_type}" unless extension

  filename = "#{base_filename}#{extension}"
  File.binwrite(filename, response.body)
  filename
end

def download_and_convert_image(options, url_validator: method(:validate_url), http_get: PublicHttp.method(:get))
  return if options['image'].to_s.strip.empty?

  avatar_url = url_validator.call(options['image'])
  base_filename = "#{AV_DIR}/#{chapter_slug(options['dsa-body'])}"

  source_filename = prepare_image(avatar_url, base_filename, http_get: http_get)
  filename = convert_and_save_other_images(base_filename, source_filename)
  sanitize_svg(filename)

  File.basename(filename)
ensure
  if defined?(source_filename) && source_filename && source_filename != filename && File.exist?(source_filename)
    File.delete(source_filename)
  end
end

def chapter_slug(title)
  slug = title.to_s.downcase.gsub(/[^a-z0-9]/, '')
  raise OptionParser::InvalidOption, 'chapter name must contain a letter or number' if slug.empty?

  slug
end

def process_json_argument(options, url_validator: method(:validate_url))
  title = options['dsa-body']
  feed = url_validator.call(options['rss-feed'])
  link = url_validator.call(options['site'])
  avatar_url = download_and_convert_image(options, url_validator: url_validator)
  location = validate_language_code(options['language'])

  {
    title: title,
    feed: feed,
    link: link,
    avatar: avatar_url,
    location: location
  }
end

def validate_chapter_available(ini, section_name)
  if ini.has_section?(section_name)
    raise OptionParser::InvalidOption, "a feed already uses chapter slug: #{section_name}"
  end

  existing_avatars = Dir.glob(File.join(AV_DIR, "#{section_name}.*"))
  return if existing_avatars.empty?

  raise OptionParser::InvalidOption, "an avatar already uses chapter slug: #{section_name}"
end

def main(json_arg)
  request = JSON.parse(json_arg)
  ini = IniFile.load(INI_FILE)
  section_name = chapter_slug(request['dsa-body'])
  validate_chapter_available(ini, section_name)
  options = process_json_argument(request)
  ini[section_name] = get_content(options[:title], options[:feed], options[:link], options[:avatar], options[:location])
  write_ini(ini, ini['global']['title'])
  section_name
end

if $PROGRAM_NAME == __FILE__
  json_arg = ENV.fetch('FEED_REQUEST_JSON') { ARGV.fetch(0) }
  chapter_name = main(json_arg)
  File.open(ENV['GITHUB_OUTPUT'], 'a') { |file| file.puts "chapter_slug=#{chapter_name}" } if ENV['GITHUB_OUTPUT']
end
