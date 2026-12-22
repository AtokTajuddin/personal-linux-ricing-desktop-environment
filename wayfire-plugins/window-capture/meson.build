project('window-capture', 'cpp', version: '0.1', default_options: ['cpp_std=c++17', 'warning_level=2'])
wayfire = dependency('wayfire')
wlroots = dependency('wlroots-0.20')
pixman = dependency('pixman-1')
libdrm = dependency('libdrm')
add_project_arguments('-DWLR_USE_UNSTABLE', '-DWAYFIRE_PLUGIN', language: 'cpp')
shared_module('window-capture', 'window-capture.cpp',
  dependencies: [wayfire, wlroots, pixman, libdrm],
  install: true,
  install_dir: get_option('libdir') / 'wayfire')
