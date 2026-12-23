# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"

# The release job skips this group, so these gems never run with publishing permissions.
group :development, :test do
  gem "mutant-rspec", "~> 0.17", require: false
  gem "rspec", "~> 3.13"
  gem "rubocop", "~> 1.65"
  gem "simplecov", "~> 1.0", require: false
  gem "simplecov-cobertura", "~> 4.0", require: false
  gem "webmock", "~> 5.1"
end
