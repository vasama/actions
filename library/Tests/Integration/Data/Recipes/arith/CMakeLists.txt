cmake_minimum_required(VERSION 3.24)
project(arith CXX)

add_library(arith source/arith.cpp)
target_include_directories(arith PUBLIC
	$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
	$<INSTALL_INTERFACE:include>)

install(TARGETS arith)
install(DIRECTORY include/ DESTINATION include)
