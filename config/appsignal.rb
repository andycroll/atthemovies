# AppSignal filters by exact string match, so the partial keys in
# config/initializers/filter_parameter_logging.rb do not carry over. Keep the
# two lists in step when adding a sensitive key.
APPSIGNAL_FILTER_KEYS = %w[
  email email_address password password_confirmation secret token api_key access_token authenticity_token
  authorization cookie set_cookie session_id otp salt certificate ssn cvv cvc
  appsignal_push_api_key rails_master_key origin_lock_secret
].freeze

Appsignal.configure do |config|
  config.activate_if_environment(:production)
  config.name = "At The Movies"
  config.push_api_key = ENV.fetch("APPSIGNAL_PUSH_API_KEY") { Rails.application.credentials.dig(:appsignal, :push_api_key) }

  config.filter_parameters = APPSIGNAL_FILTER_KEYS
  config.filter_session_data = APPSIGNAL_FILTER_KEYS
end
