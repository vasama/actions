#include <test_project/test_project.hpp>

#include <cstddef>
#include <cstdint>

extern "C" int LLVMFuzzerTestOneInput(uint8_t const* const data, size_t const size)
{
	if (size >= 2)
	{
		(void)test_project::sum_of_squares(data[0], data[1]);
	}
	return 0;
}
