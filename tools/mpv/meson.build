# Uchardet comes with CMake files only; this spares everyone CMake.
project('uchardet', 'cpp', version: '0.0.8', default_options: ['cpp_std=c++11'])
fs = import('fs')
sources = []
foreach line : fs.read('src/CMakeLists.txt').split('\n')
  file = line.strip()
  if file.endswith('.cpp')
    sources += 'src' / file
  endif
endforeach
lib = library('uchardet', sources, install: true)
install_headers('src/uchardet.h', subdir: 'uchardet')
import('pkgconfig').generate(lib, description: 'Encoding detector', subdirs: 'uchardet')
