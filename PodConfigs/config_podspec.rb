# -*- coding: utf-8 -*-
# Single source of truth for Overseas IMUIKitOS versions and dependencies.
# This configuration is independent from iOS/v10/PodConfigs.
module YXOSConfig
  def self.uikit_version
    "1.0.0-beta"
  end

  def self.corekit_version
    "1.0.0-beta"
  end

  def self.nimsdk_name
    "NIMSDK_LITE"
  end

  def self.nimsdk_version
    "10.11.5"
  end

  def self.nertc_version
    "5.10.15"
  end

  def self.calluikit_version
    "4.8.9"
  end

  # Set USE_SOURCE_FILES=true when the Demo should build the four UIKit
  # components from this checkout instead of the published binary Pods.
  def self.use_source_files?
    ENV["USE_SOURCE_FILES"] == "true"
  end

  # Pinned third-party versions for non-Special variants.
  def self.yxalog_version
    "2.0.1"
  end

  def self.sdwebimage_version
    "5.21.7"
  end

  def self.deployment_target
    "15.0"
  end

  def self.swift_version
    "5.0"
  end

  def self.homepage
    "https://yunxin.163.com"
  end

  def self.source_repo
    "https://github.com/zsw666/nim-uikit-oversea-ios.git"
  end

  def self.license
    { :type => "MIT", :file => "LICENSE" }
  end

  def self.author
    "yunxin engineering department"
  end

  def self.pod_target_xcconfig(spec)
    spec.pod_target_xcconfig = {
      "BUILD_LIBRARY_FOR_DISTRIBUTION" => "YES",
      "APPLICATION_EXTENSION_API_ONLY" => "NO",
      "DEBUG_INFORMATION_FORMAT" => "dwarf-with-dsym",
      "CLANG_ENABLE_EXPLICIT_MODULES" => "NO",
      "SWIFT_VERSION" => swift_version,
    }
  end
end
