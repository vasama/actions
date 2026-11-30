from conan import ConanFile
from conan.tools.cmake import cmake_layout


class TestProject(ConanFile):
	settings = "os", "arch", "compiler", "build_type"
	generators = "CMakeToolchain", "CMakeDeps"
	requires = "arith/1.0"

	def layout(self):
		cmake_layout(self)
