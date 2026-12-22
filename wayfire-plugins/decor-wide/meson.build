# Wayfire 0.11.0 "decoration" plugin (source: WayfireWM/wayfire v0.11.0 plugins/decor)
# + decor-wide patch: 24px forgiving corner resize zones. Loaded by absolute path
# in place of "decoration"; keeps the decoration/* options and metadata.
project('decor-wide', 'cpp', version: '0.11.0', default_options: ['cpp_std=c++17'])
wayfire = dependency('wayfire')
deps = [wayfire, dependency('wlroots-0.20'), dependency('pixman-1'), dependency('cairo'),
        dependency('pango'), dependency('pangocairo'), dependency('wf-config')]
add_project_arguments('-DWLR_USE_UNSTABLE', '-DWAYFIRE_PLUGIN', language: 'cpp')
# Rename the plugin's own types: if the stock libdecoration.so is still mapped in a
# running Wayfire (plugin swap without re-login), identical C++ symbols would make
# this module call the stock, unpatched code.
add_project_arguments('-Ddecor=decor_wide', '-Dsimple_decorator_t=wide_simple_decorator_t',
  '-Dwayfire_decoration=wayfire_decor_wide', '-Dsimple_decoration_node_t=wide_simple_decoration_node_t',
  language: 'cpp')
# wlroots 0.20 headers pull in vulkan.h: needs vulkan-headers at build time
inc = include_directories('compat')
shared_module('decorwide',
  ['decoration.cpp', 'deco-subsurface.cpp', 'deco-button.cpp', 'deco-layout.cpp', 'deco-theme.cpp'],
  dependencies: deps,
  include_directories: inc,
  install: true,
  install_dir: get_option('libdir') / 'wayfire')
