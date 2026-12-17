require "test_helper"

class ListingsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 22, 12)
    @film = films(:alien)
    @cinema = cinemas(:brighton)
    @performance = Performance.create!(film: @film, cinema: @cinema, starting_at: 1.hour.from_now)
  end

  test "public pages render and stale suffixes permanently redirect after renames" do
    [ root_path, films_path, cinemas_path, cinema_performances_path(@cinema, date: "today") ].each do |path|
      get path
      assert_response :success
      assert_select "h1", 1
    end
    get film_path(@film)
    assert_response :moved_permanently
    assert_redirected_to film_url(@film, suffix: "alien-1979")
    @film.update!(name: "Alien restored")
    get film_path(@film, suffix: "alien-1979")
    assert_response :moved_permanently
    follow_redirect!
    assert_select "link[rel=canonical][href=?]", film_url(@film, suffix: "alien-restored-1979")
    get cinema_path(@cinema, suffix: @cinema.suffix)
    assert_response :success
    assert_select "nav[aria-label='Showing dates'] a", 15
  end

  test "cinema pages list the rest of today's showings" do
    @performance.update!(booking_url: "https://example.com/book/alien", variant: "audio_described, sing_along")
    Performance.create!(film: @film, cinema: @cinema, starting_at: 1.hour.ago)
    Performance.create!(film: films(:arrival), cinema: @cinema, starting_at: 1.day.from_now)
    hidden = Film.create!(name: "Hidden", public_id: "hiddenPublicToken12345678", hidden: true)
    Performance.create!(film: hidden, cinema: @cinema, starting_at: 2.hours.from_now)
    Performance.create!(film: films(:arrival), cinema: cinemas(:london), starting_at: 2.hours.from_now)

    get cinema_path(@cinema, suffix: @cinema.suffix)

    assert_equal [ "Alien" ], css_select("section h3 a").map(&:text)
    assert_select "a[href=?]", "https://example.com/book/alien", text: "13:00"
    assert_select "p", "2D · audio described, sing along"
    assert_no_match "11:00", response.body
    @performance.destroy!
    get cinema_path(@cinema, suffix: @cinema.suffix)
    assert_select "p", "No more showings today."
  end

  test "public pages describe themselves for search results" do
    @film.update!(overview: "The crew of the Nostromo answer a distress call.")
    {
      root_path => [ "At The Movies", /\AWhat's showing at \d+ UK cinemas/ ],
      films_path => [ "Films · At The Movies", /\AFilms showing at UK cinemas/ ],
      cinemas_path => [ "Cinemas · At The Movies", /\AFind a UK cinema/ ],
      film_path(@film, suffix: @film.suffix) => [ "Alien · At The Movies", "The crew of the Nostromo answer a distress call." ],
      film_path(films(:arrival), suffix: "arrival-2016") => [ "Arrival · At The Movies", "Upcoming showings of Arrival (2016) at UK cinemas." ],
      cinema_path(@cinema, suffix: @cinema.suffix) => [ "Duke's at Komedia · At The Movies", "What's showing today at Duke's at Komedia, 44–47 Gardner Street, Brighton, BN1 1UN." ],
      cinema_performances_path(@cinema, date: "2026-10-23") => [ "Showings at Duke's at Komedia on Friday 23 October · At The Movies", "Showtimes at Duke's at Komedia on Friday 23 October 2026." ]
    }.each do |path, (title, description)|
      get path
      assert_select "title", title
      assert_select "meta[name=description]", 1
      assert_match description, css_select("meta[name=description]").sole["content"]
    end
    { "today" => "2026-10-22", "tomorrow" => "2026-10-23", "2026-10-24" => "2026-10-24" }.each do |date, canonical_date|
      get cinema_performances_path(@cinema, date: date)
      assert_select "link[rel=canonical][href=?]", cinema_performances_url(@cinema, date: canonical_date)
      assert_select "head meta[property='og:url'][content=?]", cinema_performances_url(@cinema, date: canonical_date)
    end
    @film.update!(name: "Dr. Strangelove or: How I Learned to Stop Worrying and Love the Bomb")
    get film_path(@film, suffix: @film.suffix)
    assert_select "title", "Dr. Strangelove or: How I Learned to Stop Worrying and Love the Bomb · At The Movies"
  end

  test "shared links get a preview card, with the poster when a film has one" do
    @film.update!(overview: "In space no one can hear you scream.")
    get film_path(@film, suffix: @film.suffix)
    assert_select "head meta[property='og:image']", 0
    @film.poster.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "poster.png", content_type: "image/png")

    get film_path(@film, suffix: @film.suffix)
    assert_select "head meta[property='og:title'][content=?]", "Alien"
    assert_select "head meta[property='og:description'][content=?]", "In space no one can hear you scream."
    assert_select "head meta[property='og:site_name'][content=?]", "At The Movies"
    assert_select "head meta[property='og:type'][content=?]", "website"
    assert_select "head meta[name='twitter:card'][content=?]", "summary"
    image = css_select("head meta[property='og:image']").sole["content"]
    assert_match %r{\Ahttp://www\.example\.com/rails/active_storage/representations/}, image
    assert_select "head meta[property='og:url'][content=?]", film_url(@film, suffix: "alien-1979")
    {
      "iMessage" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_11_1) AppleWebKit/601.2.4 (KHTML, like Gecko) Version/9.0.1 Safari/601.2.4 facebookexternalhit/1.1 Facebot Twitterbot/1.0",
      "Teams" => "Mozilla/5.0 (Windows NT 6.1; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/56.0.2924.87 Safari/537.36 SkypeUriPreview Preview/0.5"
    }.each do |app, user_agent|
      get film_path(@film, suffix: @film.suffix), headers: { "User-Agent" => user_agent }
      assert_response :success, app
      assert_select "head meta[property='og:image']", 1
    end

    get cinema_path(@cinema, suffix: @cinema.suffix)
    assert_select "head meta[property='og:title'][content=?]", "Duke's at Komedia"
    assert_select "head meta[property='og:image']", 0
    get root_path
    assert_select "head meta[property='og:title'][content=?]", "At The Movies"
  end

  test "film search results are not indexed but the films index is" do
    get films_path, params: { q: "alien" }
    assert_select "meta[name=robots][content=?]", "noindex, follow"
    [ films_path, films_path(q: " ") ].each do |path|
      get path
      assert_select "meta[name=robots]", 0
    end
  end

  test "JSON exposes public identities and conventional keys without envelopes" do
    @film.external_identifiers.create!(source: "imdb_title", value: "tt0078748")
    get "/api/films/#{@film.public_id}"
    assert_response :success
    assert_equal @film.public_id, response.parsed_body["id"]
    assert_equal({ "imdb" => "tt0078748" }, response.parsed_body["external_ids"])
    assert_equal %w[backdrop_url event external_ids id name overview performances_count poster_url runtime tagline url year], response.parsed_body.keys.sort
    @performance.update!(festival: "Cinecity 2026")
    get "/api/cinemas/#{@cinema.public_id}/performances"
    assert_response :success
    assert_equal @film.public_id, response.parsed_body.sole["film_id"]
    assert_equal "Cinecity 2026", response.parsed_body.sole["festival"]
    assert_equal @cinema.public_id, response.parsed_body.sole["cinema_id"]
    get cinema_performances_path(@cinema, date: "today")
    assert_select "p", text: /Cinecity 2026/
    get "/api/films/#{@film.public_id}/cinemas"
    assert_equal [ @cinema.public_id ], response.parsed_body.map { |cinema| cinema["id"] }
  end

  test "hidden films disappear from every public listing while events remain" do
    @film.update!(event: true)
    get "/api/films"
    assert_equal [ @film.public_id ], response.parsed_body.map { |film| film["id"] }
    @film.update!(hidden: true)
    get "/api/films"
    assert_equal [], response.parsed_body
    get "/api/cinemas/#{@cinema.public_id}/performances"
    assert_equal [], response.parsed_body
    get "/api/films/#{@film.public_id}"
    assert_response :not_found
    get film_path(@film, suffix: @film.suffix)
    assert_response :not_found
  end

  test "invalid dates are rejected and undated showings redirect to today" do
    get cinema_performances_path(@cinema)
    assert_redirected_to cinema_performances_path(@cinema, date: "today")
    %w[20260230 2026-02-30 2026-1-2 nonsense].each do |date|
      get "/api/cinemas/#{@cinema.public_id}/performances", params: { date: date }
      assert_response :bad_request
    end
    get cinemas_path, params: { near: "91,0" }
    assert_response :bad_request
  end

  test "list and hash query values get the same answers as malformed strings" do
    [ [ "alien" ], { "x" => "alien" } ].each do |value|
      get films_path, params: { q: value }
      assert_response :success
      assert_select "a[href^=?]", film_path(@film), 0
      get cinemas_path, params: { near: value }
      assert_response :bad_request
      get "/api/cinemas/#{@cinema.public_id}/performances", params: { date: value }
      assert_response :bad_request
      assert_equal "Use YYYY-MM-DD, today or tomorrow", response.parsed_body["error"]
    end
  end

  test "unauthenticated users cannot reach operator reads or mutations" do
    get operator_films_path
    assert_redirected_to new_session_path
    get edit_operator_cinema_path(@cinema)
    assert_redirected_to new_session_path
    patch operator_film_path(@film), params: { film: { name: "Changed" } }
    assert_redirected_to new_session_path
    patch operator_cinema_path(@cinema), params: { cinema: { name: "Changed" } }
    assert_redirected_to new_session_path
    post merge_operator_film_path(@film), params: { target_id: films(:arrival).public_id }
    assert_redirected_to new_session_path
    post search_tmdb_operator_film_path(@film)
    assert_redirected_to new_session_path
    assert_equal "Alien", @film.reload.name
    assert_equal "Duke's at Komedia", @cinema.reload.name
  end

  test "direct uploads are not offered because operators upload through forms" do
    data = "poster"
    [ rails_direct_uploads_url, rails_direct_uploads_url(format: :json) ].each do |url|
      assert_no_difference "ActiveStorage::Blob.count" do
        post url, as: :json, params: { blob: { filename: "poster.png", byte_size: data.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(data), content_type: "image/png" } }
      end
      assert_response :not_found
    end
  end

  test "operators can update runtime, add aliases and mark no-match" do
    sign_in_as(users(:one))
    patch operator_film_path(@film), params: { film: { runtime: 118, enrichment_state: "no_match" }, alternate_name: "Alien restored" }
    assert_redirected_to edit_operator_film_path(@film)
    assert_equal 118, @film.reload.runtime
    assert_equal "no_match", @film.enrichment_state
    assert_equal @film, Film.resolve_title!("Alien restored")
    get edit_operator_film_path(@film)
    assert_response :success
    assert_select "label[for=film_runtime]"
    @film.update!(hidden: true)
    get operator_films_path, params: { q: "Alien" }
    assert_select "a[href=?]", edit_operator_film_path(@film), text: "Alien"
  end

  test "operators linking a TMDB film another film holds merge into that film" do
    sign_in_as(users(:one))
    films(:arrival).external_identifiers.create!(source: "tmdb_movie", value: "329865")
    patch operator_film_path(@film), params: { film: { runtime: 117 }, tmdb_id: "329865" }
    assert_redirected_to edit_operator_film_path(films(:arrival))
    assert_not Film.exists?(@film.id)
    assert_equal films(:arrival), Film.resolve_title!("Alien")
  end
end
