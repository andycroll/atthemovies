class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  # Link preview crawlers for iMessage and Teams send old Safari and Chrome user agents.
  allow_browser versions: :modern, unless: -> { request.user_agent.to_s.match?(/facebookexternalhit|SkypeUriPreview/) }

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private
    def listing_date
      case params[:date]
      when nil, "today" then Date.current
      when "tomorrow" then Date.tomorrow
      else
        raise ArgumentError, "Use YYYY-MM-DD, today or tomorrow" unless params[:date].to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        Date.iso8601(params[:date])
      end
    end

    def near_coordinates
      coordinates = params[:near].to_s.split(",").map { |value| Float(value, exception: false) }
      raise ArgumentError, "Use near=LATITUDE,LONGITUDE" unless coordinates.length == 2 && coordinates[0]&.between?(-90, 90) && coordinates[1]&.between?(-180, 180)
      coordinates
    end

    def within_miles
      miles = Float(params.fetch(:within, 10).to_s, exception: false)
      raise ArgumentError, "Use within=MILES from 1 to 500" unless miles&.between?(1, 500)
      miles
    end

    # Miles from params[:near] to each cinema within the radius, nearest first
    def nearby_miles(cinemas, within)
      coordinates = near_coordinates
      cinemas.index_with { |cinema| cinema.distance_from(*coordinates) / 1.609344 }.select { |_, miles| miles <= within }.sort_by(&:last).to_h
    end
end
