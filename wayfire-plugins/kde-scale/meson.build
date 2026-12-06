project('kde-scale', 'cpp', version: '0.1', default_options: ['cpp_std=c++17', 'warning_level=2'])
wayfire = dependency('wayfire')
add_project_arguments('-DWLR_USE_UNSTABLE', '-DWAYFIRE_PLUGIN', language: 'cpp')
shared_module('kde-scale', 'kde-scale.cpp',
  dependencies: wayfire,
  install: true,
  install_dir: get_option('libdir') / 'wayfire')
