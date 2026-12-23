# frozen_string_literal: true

require_relative "lib/ezcat/version"

Gem::Specification.new do |spec|
  spec.name = "ezcat"
  spec.version = Ezcat::VERSION
  spec.authors = ["Zac"]
  spec.email = ["579103+7a6163@users.noreply.github.com"]

  spec.summary = "Unofficial Ruby client for the T-Cat (黑貓宅急便) contract-customer waybill API."
  spec.description = "黑貓宅急便（統一速達）契客「印單 API 平台」的非官方 Ruby client：查郵號、開立與下載託運單、" \
                     "呼叫黑貓、逆物流、查貨態。與統一速達的 ezcat 印單軟體無關。"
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
