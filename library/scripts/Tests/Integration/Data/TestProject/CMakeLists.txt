cmake_minimum_required(VERSION 3.24)
project(test_project CXX)

option(TEST_PROJECT_FAILING_TEST "Add a test that always fails." OFF)

find_package(arith REQUIRED)

add_library(test_project source/test_project.cpp)
target_include_directories(test_project PUBLIC include)
target_link_libraries(test_project PUBLIC arith::arith)

enable_testing()

add_executable(test_project_tests test/main.cpp)
target_link_libraries(test_project_tests PRIVATE test_project)
add_test(NAME test_project_tests COMMAND test_project_tests)

if(TEST_PROJECT_FAILING_TEST)
	add_test(NAME test_project_failing COMMAND ${CMAKE_COMMAND} -E false)
endif()

if(BUILD_FUZZ_TESTING)
	add_executable(test_project_fuzz fuzz/fuzz.cpp)
	target_link_libraries(test_project_fuzz PRIVATE test_project)
	target_link_options(test_project_fuzz PRIVATE -fsanitize=fuzzer)
	add_test(NAME test_project_fuzz COMMAND test_project_fuzz -runs=0 -max_len=8)
	set_tests_properties(test_project_fuzz PROPERTIES LABELS fuzz-test)
endif()
