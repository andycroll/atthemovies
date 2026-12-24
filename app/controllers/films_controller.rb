class FilmsController < ApplicationController
  allow_unauthenticated_access

  def index
    @films = Film.showing.with_attached_poster
    if params[:q].present?
      query = "%#{Film.sanitize_sql_like(params[:q].to_s.strip)}%"
      @films = Film.visible.where("name LIKE ?", query).with_attached_poster.order(:name)
    end
  end

  def show
    @film = Film.visible.find_by!(public_id: params[:id])
    @canonical_url = film_url(@film, suffix: @film.suffix)
    if params[:suffix] != @film.suffix
      redirect_to @canonical_url, status: :moved_permanently
    else
      @performances = @film.performances.upcoming.includes(:cinema).to_a
      if params[:near].present?
        @within = within_miles
        @miles = nearby_miles(@performances.map(&:cinema).uniq, @within)
        @performances.select! { |performance| @miles.key?(performance.cinema) }
      end
      # Showings are in time order, so this lists cinemas by their next showing
      @cinemas = @performances.map(&:cinema).uniq
    end
  rescue ArgumentError
    render plain: "Use near=LATITUDE,LONGITUDE and within=MILES from 1 to 500", status: :bad_request
  end
end
