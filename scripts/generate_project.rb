#!/usr/bin/env ruby
# frozen_string_literal: true
require 'xcodeproj'
require 'pathname'

root = File.expand_path('..', __dir__)
project_path = File.join(root, 'HiHey.xcodeproj')
project = File.exist?(project_path) ? Xcodeproj::Project.open(project_path) : Xcodeproj::Project.new(project_path)
target = project.targets.find { |item| item.name == 'HiHey' } || project.new_target(:application, 'HiHey', :ios, '16.0')
# Retain technical project/target paths while using the current app product name.
target.product_name = 'Hala'
target.product_reference.path = 'Hala.app'
source_group = project.main_group.find_subpath('HiHey', true)
source_group.set_source_tree('<group>')
source_group.path = 'HiHey'
config_group = project.main_group.find_subpath('Configuration', true)
config_group.path = 'Configuration'
config_ref = config_group.files.find { |item| item.path == 'Base.xcconfig' } || config_group.new_file('Base.xcconfig')

Dir.glob(File.join(root, 'HiHey', '**', '*')).sort.each do |path|
  next if File.directory?(path)
  next if path.include?('.xcassets/')
  relative = Pathname(path).relative_path_from(Pathname(File.join(root, 'HiHey'))).to_s
  file = source_group.files.find { |item| item.path == relative } || source_group.new_file(relative)
  target.source_build_phase.add_file_reference(file, true) if File.extname(path) == '.swift'
  if ['.storyboard', '.xcprivacy', '.ttf'].include?(File.extname(path)) || relative.start_with?('Resources/Fonts/OFL-')
    target.resources_build_phase.add_file_reference(file, true)
  end
end
assets = 'Resources/Assets.xcassets'
ref = source_group.files.find { |file| file.path == assets } || source_group.new_file(assets)
target.resources_build_phase.add_file_reference(ref, true)
# xcodeproj's SDK catalogue may predate the installed Xcode. Reference the
# selected SDK instead of embedding its catalogue's iOS18.0 absolute suffix.
project.files.each do |file|
  next unless file.path&.end_with?('.framework') && file.path.include?('System/Library/Frameworks/')
  file.path = 'System/Library/Frameworks/' + File.basename(file.path)
  file.source_tree = 'SDKROOT'
end
target.build_configurations.each do |config|
  config.base_configuration_reference = config_ref
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
  config.build_settings.delete('APS_ENVIRONMENT')
  config.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = config.name == 'Debug' ? 'DEBUG $(inherited)' : '$(inherited)'
  config.build_settings['CLANG_ENABLE_MODULES'] = 'YES'
  config.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'YES'
end
project.build_configurations.each { |config| config.build_settings['PRODUCT_NAME'] = 'Hala' }
project.root_object.attributes['LastSwiftUpdateCheck'] = '2600'
project.root_object.attributes['TargetAttributes'] = {target.uuid => {'CreatedOnToolsVersion' => '26.0', 'SystemCapabilities' => {'com.apple.SignInWithApple' => {'enabled' => 1}}}}
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
scheme.save_as(project_path, 'HiHey', true)
puts "Generated #{project_path} (#{target.source_build_phase.files.count} Swift source files). No build was run."
