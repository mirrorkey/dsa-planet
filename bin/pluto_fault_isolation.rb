# frozen_string_literal: true

# Pluto does not rescue errors around each feed refresh. Rake loads this file in
# the Pluto process through RUBYOPT so one malformed feed does not stop the loop.

require 'pluto/update'

module Pluto
  # Keep the wrapped method private to match Pluto's API.
  module FeedRefreshIsolation
    private

    def refresh_feed_worker(feed_rec)
      super
    rescue StandardError => e
      key = feed_rec.respond_to?(:key) ? feed_rec.key : feed_rec
      url = feed_rec.respond_to?(:feed_url) ? feed_rec.feed_url : 'unknown url'
      # `::warning::` surfaces this as an annotation in GitHub Actions logs.
      warn "::warning::skipped feed '#{key}' (#{url}): #{e.class}: #{e.message}"
    end
  end
end

if Pluto::FeedRefresher.private_method_defined?(:refresh_feed_worker) ||
   Pluto::FeedRefresher.method_defined?(:refresh_feed_worker)
  Pluto::FeedRefresher.prepend(Pluto::FeedRefreshIsolation)
else
  warn '::warning::pluto_fault_isolation: Pluto::FeedRefresher#refresh_feed_worker not ' \
       'found; per-feed fault isolation was not applied (pluto internals may have changed)'
end
