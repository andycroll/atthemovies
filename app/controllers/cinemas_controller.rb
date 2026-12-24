class CinemasController < ApplicationController
  allow_unauthenticated_access

  def index
    @cinemas = Cinema.order(:name).to_a
    if params[:near].present?
      coordinates = near_coordinates
      @cinemas.sort_by! { |cinema| cinema.distance_from(*coordinates) }
    end
  rescue ArgumentError
    render plain: "Use near=LATITUDE,LONGITUDE", status: :bad_request
  end

  def show
    @cinema = Cinema.find_by!(public_id: params[:id])
    @canonical_url = cinema_url(@cinema, suffix: @cinema.suffix)
    if params[:suffix] != @cinema.suffix
      redirect_to @canonical_url, status: :moved_permanently
    else
      @performances = @cinema.performances.publicly_visible.on(Date.current).includes(:film)
    end
  end
end
