#include <test_project/test_project.hpp>

#include <arith/arith.hpp>

int test_project::sum_of_squares(int const a, int const b)
{
	return arith::square(a) + arith::square(b);
}
