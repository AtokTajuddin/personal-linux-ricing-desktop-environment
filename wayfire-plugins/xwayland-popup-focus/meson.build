project('xwayland-popup-focus', 'cpp', version: '0.1', default_options: ['cpp_std=c++17', 'warning_level=2'])
wayfire = dependency('wayfire')
wlroots = dependency('wlroots-0.20')
xcb = dependency('xcb')
add_project_arguments('-DWLR_USE_UNSTABLE', '-DWAYFIRE_PLUGIN', language: 'cpp')
shared_module('xwayland-popup-focus', 'xwayland-popup-focus.cpp',
  dependencies: [wayfire, wlroots, xcb],
  install: true,
  install_dir: get_option('libdir') / 'wayfire')
