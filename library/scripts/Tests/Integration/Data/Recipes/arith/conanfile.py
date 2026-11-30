from conan import ConanFile
from conan.tools.cmake import CMake, cmake_layout


class Arith(ConanFile):
	name = "arith"
	version = "1.0"

	settings = "os", "arch", "compiler", "build_type"
	generators = "CMakeToolchain"
	exports_sources = "CMakeLists.txt", "include/*", "source/*"

	def layout(self):
		cmake_layout(self)

	def build(self):
		cmake = CMake(self)
		cmake.configure()
		cmake.build()

	def package(self):
		CMake(self).install()

	def package_info(self):
		self.cpp_info.libs = ["arith"]
