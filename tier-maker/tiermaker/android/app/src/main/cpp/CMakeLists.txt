cmake_minimum_required(VERSION 3.22)
project(mumusic_pocket LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
foreach(option GGML_NATIVE GGML_OPENMP LLAMA_BUILD_COMMON LLAMA_BUILD_TESTS LLAMA_BUILD_TOOLS LLAMA_BUILD_EXAMPLES LLAMA_BUILD_SERVER GGML_LLAMAFILE)
  set(${option} OFF CACHE BOOL "" FORCE)
endforeach()
# Разные ядра ggml (baseline + dotprod/i8mm) с выбором при запуске:
# кросс-сборка без GGML_NATIVE теряет ARM-оптимизации и замедляет модель в разы.
set(GGML_BACKEND_DL ON CACHE BOOL "" FORCE)
set(GGML_CPU_ALL_VARIANTS ON CACHE BOOL "" FORCE)
# 16-КБ страницы ядра (Android 15+): флаг глобально для всех общих библиотек дерева.
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -Wl,-z,max-page-size=16384")
set(LLAMA_SRC "${CMAKE_CURRENT_SOURCE_DIR}/../../../.pocket/llama.cpp-9ab072ebbe8ae679f6a35090979fe58c8659dc11")
add_subdirectory("${LLAMA_SRC}" llama-build EXCLUDE_FROM_ALL)
add_library(pocket SHARED pocket.cpp)
target_link_libraries(pocket PRIVATE llama android log)
