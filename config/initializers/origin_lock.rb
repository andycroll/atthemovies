# Rejects requests that did not come through Cloudflare, which sets a secret
# X-Origin-Lock header. Off until ORIGIN_LOCK_SECRET is set. See
# docs/runbooks/deploy-to-hatchbox.md, Chunk 5.
class OriginLock
  OPEN_PATHS = %w[ /up ].freeze

  def initialize(app, secrets)
    @app = app
    @secrets = Array(secrets)

    raise ArgumentError, "OriginLock secrets must not be blank" if @secrets.empty? || @secrets.any?(&:blank?)
  end

  def call(env)
    sent = env.delete("HTTP_X_ORIGIN_LOCK").to_s

    if OPEN_PATHS.include?(env["PATH_INFO"]) || @secrets.any? { |secret| ActiveSupport::SecurityUtils.secure_compare(sent, secret) }
      @app.call(env)
    else
      [ 403, { "content-type" => "text/plain" }, [ "Forbidden" ] ]
    end
  end
end

if ENV["ORIGIN_LOCK_SECRET"].present?
  Rails.application.config.middleware.insert_before 0, OriginLock, ENV["ORIGIN_LOCK_SECRET"].split(",").map(&:strip)
end
