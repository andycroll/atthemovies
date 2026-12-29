module ApplicationHelper
  # The days a cinema's date picker links to: today and the next fortnight
  def listed_dates
    Date.current..(Date.current + 14)
  end
end
