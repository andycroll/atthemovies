require "test_helper"

class OriginLockTest < ActiveSupport::TestCase
  SECRET = "s3cret"

  setup do
    @app = OriginLock.new(->(env) { [ 200, {}, [ env["HTTP_X_ORIGIN_LOCK"].to_s ] ] }, SECRET)
  end

  test "passes a request carrying the secret and strips it before the app sees it" do
    status, _, body = call("/", "HTTP_X_ORIGIN_LOCK" => SECRET)

    assert_equal 200, status
    assert_equal [ "" ], body
  end

  test "passes a request carrying any accepted secret, for rotation" do
    app = OriginLock.new(->(_env) { [ 200, {}, [] ] }, %w[ old new ])

    %w[ old new ].each do |key|
      status, = app.call(Rack::MockRequest.env_for("/", "HTTP_X_ORIGIN_LOCK" => key))

      assert_equal 200, status, key
    end
  end

  test "refuses to build with an empty secret" do
    [ "", " ", [ "old", "" ] ].each do |secrets|
      assert_raises(ArgumentError) { OriginLock.new(->(_env) { }, secrets) }
    end
  end

  test "rejects a request without the secret or with the wrong one" do
    [ {}, { "HTTP_X_ORIGIN_LOCK" => "nope" }, { "HTTP_X_ORIGIN_LOCK" => "#{SECRET}x" } ].each do |headers|
      status, = call("/", headers)

      assert_equal 403, status, headers.inspect
    end
  end

  test "lets the health check through without the secret, and strips it if sent" do
    OriginLock::OPEN_PATHS.each do |path|
      assert_equal 200, call(path).first, path
      assert_equal [ "" ], call(path, "HTTP_X_ORIGIN_LOCK" => SECRET).last, path
    end
  end

  test "locks paths that only start with a health check" do
    %w[ /up/stops /upload /dashboard ].each do |path|
      status, = call(path)

      assert_equal 403, status, path
    end
  end

  private
    def call(path, env = {})
      @app.call(Rack::MockRequest.env_for(path, env))
    end
end
