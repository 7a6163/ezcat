# frozen_string_literal: true

require_relative "lib/ezcat/version"

Gem::Specification.new do |spec|
  spec.name = "ezcat"
  spec.version = Ezcat::VERSION
  spec.authors = ["Zac"]
  spec.email = ["579103+7a6163@users.noreply.github.com"]

  spec.summary = "Unofficial Ruby client for the T-Cat (黑貓宅急便) contract-customer waybill API."
  spec.description = "Look up postal codes, create and download waybills, request pickups, handle returns and track " \
                     "parcels through the waybill API that T-Cat offers its contract customers. Unofficial: not " \
                     "affiliated with President Transnet Corp. or its ezcat desktop software."
  spec.homepage = "https://github.com/7a6163/ezcat"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["github_repo"] = "ssh://github.com/7a6163/ezcat" # links the GitHub Packages gem to this repo
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  spec.require_paths = ["lib"]
end
