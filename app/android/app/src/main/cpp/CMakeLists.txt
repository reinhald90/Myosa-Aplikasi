# CMake untuk library native Myosa (NDK) — v7.3.0
cmake_minimum_required(VERSION 3.18)
project("myosa_native" LANGUAGES CXX)

add_library(myosa_native SHARED myosa_native.cpp)
set_target_properties(myosa_native PROPERTIES CXX_STANDARD 17)
target_link_libraries(myosa_native log)
